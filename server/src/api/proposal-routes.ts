import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { AUTHOR_BY_ORIGIN, decideProposal } from '../domain/proposal-service.js';
import { describeOp } from '../domain/op-summary.js';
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
      `select cp.id, cp.plan_id, cp.base_version_id, cp.origin, cp.origin_client, cp.title, cp.summary,
              cp.rationale, cp.assumptions, cp.scope, cp.effective_from, cp.unverified_claims,
              cp.created_at, cp.decided_at, cp.resulting_version_id,
              -- eskirgan holat har o'qishda joriy versiya bilan solishtirib aniqlanadi
              case when cp.status = 'pending' and pl.current_version_id is distinct from cp.base_version_id
                   then 'stale' else cp.status end as status
         from change_proposals cp join plans pl on pl.id = cp.plan_id
        where cp.user_id=$1 and ($3::uuid is null or cp.plan_id=$3)
          and ($2::text is null or (case when cp.status='pending' and pl.current_version_id is distinct from cp.base_version_id
                                         then 'stale' else cp.status end) = $2)
        order by cp.created_at desc limit 100`,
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

    let diff = null, warnings: unknown[] = [], applyError: string | null = null, opSummaries: string[] = [];
    try {
      const before = await loadSnapshot(pool, prop.plan_id, isStale ? currentVersionId : prop.base_version_id);
      opSummaries = (prop.ops as PlanOp[]).map((o) => describeOp(o, before, prop.ops as PlanOp[]));
      // Oldindan ko'rish ham qabul qilishdagi muallif qoidalari bilan (AI / foydalanuvchi).
      const res = applyOps(before, prop.ops as PlanOp[], { author: AUTHOR_BY_ORIGIN[prop.origin as keyof typeof AUTHOR_BY_ORIGIN] ?? 'ai_chat' });
      diff = diffSnapshots(before, res.snapshot);
      warnings = res.warnings;
    } catch (e) {
      applyError = (e as Error).message;
    }
    return {
      proposal: { ...prop, status: isStale && prop.status === 'pending' ? 'stale' : prop.status },
      isStale, currentVersionId, diff, warnings, applyError, opSummaries,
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
      /** Faqat tanlangan operatsiyalar (indekslar) qabul qilinadi; muallif AI bo'lib qoladi — qoidalar amal qiladi. */
      selectedOps: z.array(z.number().int().min(0).max(99)).min(1).max(100).optional(),
      declineReason: z.string().max(500).optional(),
      declinePersistence: z.enum(['once', 'never_again']).optional(),
      effectiveFrom: isoDate.optional(),
    }).refine((b) => !(b.editedOps && b.selectedOps), 'editedOps va selectedOps birga yuborilmaydi').parse(req.body);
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
