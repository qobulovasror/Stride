import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool, tx } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { actionDefinitionInput, goalInput, isoDate, phaseInput } from '../domain/types.js';
import { createVersion, diffSnapshots, loadSnapshot, regenerateOccurrences } from '../db/plan-repo.js';
import { applyOps, planOps } from '../domain/plan-ops.js';
import { createProposal, dailyCapacity, decideProposal, rollbackToVersion } from '../domain/proposal-service.js';
import { phasesNeedingReview } from '../domain/schedule.js';
import { err } from '../domain/errors.js';
import { todayIn } from '../domain/dates.js';

const createPlanBody = z.object({
  goal: goalInput,
  planTitle: z.string().min(1).max(200).optional(),
  phases: z.array(phaseInput).default([]),
  actions: z.array(actionDefinitionInput).default([]),
  startOn: isoDate.optional(),
});

export async function planRoutes(app: FastifyInstance) {
  app.addHook('preHandler', authHook);

  app.get('/v1/plans', async (req) => {
    const p = principal(req);
    const r = await pool.query(
      `select pl.id, pl.title, pl.current_version_id, pl.updated_at, g.id as goal_id, g.title as goal_title,
              g.domain, g.status as goal_status, g.priority, v.version_no
         from plans pl
         left join goals g on g.id = pl.goal_id
         left join plan_versions v on v.id = pl.current_version_id
        where pl.user_id = $1 order by g.priority nulls last, pl.updated_at desc`, [p.userId],
    );
    return { plans: r.rows };
  });

  /** AI ishlamasa ham qo'lda reja yaratish mumkin. */
  app.post('/v1/plans', async (req, reply) => {
    const p = principal(req);
    const body = createPlanBody.parse(req.body);
    const today = todayIn(p.timezone);
    const startOn = body.startOn ?? today;
    const out = await tx(async (c) => {
      const g = await c.query(
        `insert into goals (user_id, title, description, domain, status, priority, baseline, outcome_criterion, commitment)
         values ($1,$2,$3,$4,$5,$6,$7,$8,$9) returning id`,
        [p.userId, body.goal.title, body.goal.description ?? null, body.goal.domain, body.goal.status,
         body.goal.priority, body.goal.baseline ?? null, body.goal.outcomeCriterion ?? null, body.goal.commitment],
      );
      const goalId = g.rows[0].id as string;
      const pl = await c.query('insert into plans (user_id, goal_id, title) values ($1,$2,$3) returning id',
        [p.userId, goalId, body.planTitle ?? body.goal.title]);
      const planId = pl.rows[0].id as string;
      const versionId = await createVersion(c, {
        userId: p.userId, planId, parentVersionId: null, author: 'user',
        reason: 'Qo‘lda yaratildi', effectiveFrom: startOn, snapshot: { phases: body.phases, actions: body.actions },
      });
      await c.query('update plans set current_version_id=$2 where id=$1', [planId, versionId]);
      const regen = await regenerateOccurrences(c, {
        userId: p.userId, planId, versionId,
        snapshot: { planId, versionId, versionNo: 1, title: body.planTitle ?? body.goal.title, phases: body.phases, actions: body.actions },
        effectiveFrom: startOn,
      });
      return { planId, versionId, goalId, regen };
    });
    return reply.status(201).send(out);
  });

  app.get('/v1/plans/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query('select id, title, current_version_id, goal_id from plans where id=$1 and user_id=$2', [id, p.userId]);
    if (!r.rows[0]) throw err.notFound('Reja');
    if (!r.rows[0].current_version_id) return { plan: r.rows[0], snapshot: null, phaseReviewDue: [] };
    const snapshot = await loadSnapshot(pool, id, r.rows[0].current_version_id);
    const goal = await pool.query('select * from goals where id=$1', [r.rows[0].goal_id]);
    return {
      plan: r.rows[0], goal: goal.rows[0] ?? null, snapshot,
      // Sana o'tgani bilan yuklama avtomatik oshmaydi — faqat ko'rib chiqish signali.
      phaseReviewDue: phasesNeedingReview(snapshot, todayIn(p.timezone)).map((x) => x.stableKey),
    };
  });

  app.get('/v1/plans/:id/versions', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `select v.id, v.version_no, v.author, v.reason, v.effective_from, v.created_at, v.parent_version_id,
              v.proposal_id, (v.id = pl.current_version_id) as is_current
         from plan_versions v join plans pl on pl.id = v.plan_id
        where v.plan_id=$1 and v.user_id=$2 order by v.version_no desc`, [id, p.userId],
    );
    // Begona reja uchun bo'sh ro'yxat emas, boshqa yo'llar kabi 404: mavjudligi ham oshkor bo'lmaydi.
    if (!r.rows.length) throw err.notFound('Reja');
    return { versions: r.rows };
  });

  app.get('/v1/plans/:id/versions/:versionId/diff', async (req) => {
    const p = principal(req);
    const { id, versionId } = z.object({ id: z.uuid(), versionId: z.uuid() }).parse(req.params);
    const v = await pool.query('select parent_version_id from plan_versions where id=$1 and plan_id=$2 and user_id=$3',
      [versionId, id, p.userId]);
    if (!v.rows[0]) throw err.notFound('Versiya');
    const after = await loadSnapshot(pool, id, versionId);
    if (!v.rows[0].parent_version_id) return { diff: diffSnapshots({ ...after, phases: [], actions: [] }, after) };
    const before = await loadSnapshot(pool, id, v.rows[0].parent_version_id);
    return { diff: diffSnapshots(before, after) };
  });

  /** Qo'lda tahrir ham AYNI taklif/qo'llash xizmatidan o'tadi. */
  app.post('/v1/plans/:id/edit', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({
      ops: planOps,
      reason: z.string().min(1).max(500),
      effectiveFrom: isoDate.optional(),
      baseVersionId: z.uuid().optional(),
      /** "Faqat bugun" — sessiya chetlanishi (reja versiyasi o'zgarmaydi); standart — bundan keyingi takrorlar. */
      scope: z.enum(['today', 'future_occurrences']).default('future_occurrences'),
    }).parse(req.body);
    const plan = await pool.query('select current_version_id from plans where id=$1 and user_id=$2', [id, p.userId]);
    if (!plan.rows[0]?.current_version_id) throw err.notFound('Reja versiyasi');
    const baseVersionId = body.baseVersionId ?? plan.rows[0].current_version_id;
    const capacity = await dailyCapacity(pool, p.userId);
    const created = await createProposal(pool, { userId: p.userId, timezone: p.timezone, origin: 'user', dailyCapacityMin: capacity }, {
      planId: id, baseVersionId, title: body.reason, summary: body.reason,
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: body.scope,
      effectiveFrom: body.effectiveFrom, ops: body.ops, unverifiedClaims: [],
    });
    if (created.status === 'stale') throw err.stalePlan(baseVersionId, plan.rows[0].current_version_id);
    const decided = await decideProposal({ userId: p.userId, timezone: p.timezone, actor: 'user' },
      { proposalId: created.id, decision: 'accept' });
    return { ...decided, diff: created.diff, proposalId: created.id };
  });

  /** Qo'llashdan oldin natijani ko'rish (hech narsa saqlanmaydi). */
  app.post('/v1/plans/:id/preview', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({ ops: planOps }).parse(req.body);
    const plan = await pool.query('select current_version_id from plans where id=$1 and user_id=$2', [id, p.userId]);
    if (!plan.rows[0]?.current_version_id) throw err.notFound('Reja versiyasi');
    const before = await loadSnapshot(pool, id, plan.rows[0].current_version_id);
    const { snapshot: after, warnings } = applyOps(before, body.ops, {
      author: 'user', dailyCapacityMin: await dailyCapacity(pool, p.userId),
    });
    return { diff: diffSnapshots(before, after), warnings };
  });

  app.post('/v1/plans/:id/rollback', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({ versionId: z.uuid() }).parse(req.body);
    return rollbackToVersion({ userId: p.userId, timezone: p.timezone }, id, body.versionId);
  });

  app.patch('/v1/goals/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = goalInput.partial().parse(req.body);
    const r = await pool.query(
      `update goals set title=coalesce($3,title), description=coalesce($4,description), status=coalesce($5,status),
              priority=coalesce($6,priority), baseline=coalesce($7,baseline), outcome_criterion=coalesce($8,outcome_criterion),
              commitment=coalesce($9,commitment), updated_at=now()
        where id=$1 and user_id=$2 returning *`,
      [id, p.userId, body.title ?? null, body.description ?? null, body.status ?? null, body.priority ?? null,
       body.baseline ?? null, body.outcomeCriterion ?? null, body.commitment ?? null],
    );
    if (!r.rows[0]) throw err.notFound('Maqsad');
    return { goal: r.rows[0] };
  });
}
