import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { decideProposal } from '../domain/proposal-service.js';
import { diffSnapshots, loadSnapshot } from '../db/plan-repo.js';
import { applyOps, planOps, type PlanOp } from '../domain/plan-ops.js';
import { isoDate } from '../domain/types.js';
import { err } from '../domain/errors.js';

export async function proposalRoutes(app: FastifyInstance) {
  app.addHook('preHandler', authHook);

  app.get('/v1/proposals', async (req) => {
    const p = principal(req);
    const q = z.object({ status: z.string().optional(), planId: z.uuid().optional() }).parse(req.query);
    const r = await pool.query(
      `select id, plan_id, base_version_id, origin, origin_client, title, summary, rationale, assumptions,
              scope, effective_from, status, unverified_claims, created_at, decided_at, resulting_version_id
         from change_proposals
        where user_id=$1 and ($2::text is null or status=$2) and ($3::uuid is null or plan_id=$3)
        order by created_at desc limit 100`,
      [p.userId, q.status ?? null, q.planId ?? null],
    );
    return { proposals: r.rows };
  });

  /** Oldin/keyin farqi shu yerda hisoblanadi; eskirgan taklif aniq belgilanadi. */
  app.get('/v1/proposals/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query('select * from change_proposals where id=$1 and user_id=$2', [id, p.userId]);
    const prop = r.rows[0];
    if (!prop) throw err.notFound('Taklif');
    const plan = await pool.query('select current_version_id from plans where id=$1', [prop.plan_id]);
    const currentVersionId = plan.rows[0]?.current_version_id as string;
    const isStale = currentVersionId !== prop.base_version_id;

    let diff = null, warnings: unknown[] = [], applyError: string | null = null;
    try {
      const before = await loadSnapshot(pool, prop.plan_id, isStale ? currentVersionId : prop.base_version_id);
      const res = applyOps(before, prop.ops as PlanOp[], { author: 'ai_chat' });
      diff = diffSnapshots(before, res.snapshot);
      warnings = res.warnings;
    } catch (e) {
      applyError = (e as Error).message;
    }
    return {
      proposal: { ...prop, status: isStale && prop.status === 'pending' ? 'stale' : prop.status },
      isStale, currentVersionId, diff, warnings, applyError,
      /** Eskirgan taklif joriy reja ustiga bosib yozilmaydi. */
      canAccept: !isStale && prop.status === 'pending' && !applyError,
    };
  });

  app.post('/v1/proposals/:id/decide', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({
      decision: z.enum(['accept', 'reject']),
      editedOps: planOps.optional(),
      declineReason: z.string().max(500).optional(),
      declinePersistence: z.enum(['once', 'never_again']).optional(),
      effectiveFrom: isoDate.optional(),
    }).parse(req.body);
    return decideProposal({ userId: p.userId, timezone: p.timezone, actor: 'user' }, { proposalId: id, ...body });
  });

  app.get('/v1/proposal-preferences', async (req) => {
    const p = principal(req);
    const r = await pool.query('select id, pattern_key, reason, created_at from proposal_preferences where user_id=$1', [p.userId]);
    return { preferences: r.rows };
  });

  /** "Yana tavsiya qilma" tanlovini bekor qilish. */
  app.delete('/v1/proposal-preferences/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    await pool.query('delete from proposal_preferences where id=$1 and user_id=$2', [id, p.userId]);
    return { ok: true };
  });
}
