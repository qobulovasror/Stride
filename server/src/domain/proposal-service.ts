import type { PoolClient } from 'pg';
import { z } from 'zod';
import { pool, tx, type Db } from '../db/pool.js';
import { createVersion, diffSnapshots, loadSnapshot, regenerateOccurrences } from '../db/plan-repo.js';
import { applyOps, normalizeEffectiveFrom, planOps, type OpAuthor, type PlanOp, type Warning } from './plan-ops.js';
import { DomainError, err } from './errors.js';
import { isoDate } from './types.js';
import { opsToOverrides } from './occurrence-override.js';
import { todayIn, type IsoDate } from './dates.js';
import { filterSnapshot, loadConsents } from '../ai/consent.js';

export const proposalInput = z.object({
  planId: z.uuid(),
  baseVersionId: z.uuid(),
  title: z.string().min(1).max(200),
  summary: z.string().min(1).max(2000),
  rationale: z.string().max(4000).optional(),
  assumptions: z.array(z.string().max(500)).default([]),
  evidenceClaimIds: z.array(z.uuid()).default([]),
  sourceIds: z.array(z.uuid()).default([]),
  scope: z.enum(['today', 'future_occurrences', 'phase_rule']).default('future_occurrences'),
  effectiveFrom: isoDate.optional(),
  ops: planOps,
  /** Manba bilan tasdiqlanmagan da'volar ochiq belgilanadi. */
  unverifiedClaims: z.array(z.object({ claim: z.string(), reason: z.string() })).default([]),
});
export type ProposalInput = z.infer<typeof proposalInput>;

export interface ProposalContext {
  userId: string;
  timezone: string;
  origin: 'ai_chat' | 'mcp' | 'import' | 'user';
  originClient?: string;
  dailyCapacityMin?: number;
}

export const AUTHOR_BY_ORIGIN: Record<ProposalContext['origin'], OpAuthor> = {
  ai_chat: 'ai_chat', mcp: 'ai_mcp', import: 'import', user: 'user',
};

/**
 * Taklif yaratish. Shu yerda operatsiyalar quruq (dry-run) qo'llanadi:
 * noto'g'ri taklif bazaga umuman tushmaydi va foydalanuvchiga oldin/keyin farqi ko'rsatiladi.
 */
export async function createProposal(db: Db, ctx: ProposalContext, input: ProposalInput) {
  const before = await loadSnapshot(db, input.planId, input.baseVersionId);
  const plan = await db.query('select current_version_id from plans where id = $1 and user_id = $2', [input.planId, ctx.userId]);
  if (!plan.rows[0]) throw err.notFound('Reja');

  const author = AUTHOR_BY_ORIGIN[ctx.origin];
  // Operatsiyalar shu yerda ham qayta tekshiriladi: funksiya to'g'ridan-to'g'ri
  // chaqirilsa ham ruxsat etilmagan maydon (masalan `originId`) o'tib ketmaydi.
  const ops = planOps.parse(input.ops);
  await assertOwnedRefs(db, ctx.userId, input, ops);
  const applyCtx = { author, dailyCapacityMin: ctx.dailyCapacityMin };
  let visible: { diff: ReturnType<typeof diffSnapshots>; warnings: Warning[] } | null = null;
  if (ctx.origin === 'mcp' || ctx.origin === 'ai_chat') {
    // AI faqat ruxsat berilgan qismni ko'radi: operatsiyalar avval shu qismda tekshiriladi,
    // shunda yashirin amal kaliti xato matni, diff yoki ogohlantirish orqali oshkor bo'lmaydi.
    const shown = filterSnapshot(before, await loadConsents(db, ctx.userId)).snapshot;
    const dry = applyOps(shown, ops, applyCtx);
    visible = { diff: diffSnapshots(shown, dry.snapshot), warnings: dry.warnings };
  }
  let applied;
  try {
    applied = applyOps(before, ops, applyCtx);
  } catch (e) {
    if (visible) throw err.invalid('Taklif joriy reja bilan mos kelmadi');
    throw e;
  }
  const { snapshot: after } = applied;
  const warnings = visible?.warnings ?? applied.warnings;
  const diff = visible?.diff ?? diffSnapshots(before, after);
  const today = todayIn(ctx.timezone);
  const effectiveFrom = normalizeEffectiveFrom(input.effectiveFrom, today);
  const stale = plan.rows[0].current_version_id !== input.baseVersionId;

  const r = await db.query(
    `insert into change_proposals
      (user_id, plan_id, base_version_id, origin, origin_client, title, summary, rationale, assumptions,
       evidence_claim_ids, source_ids, scope, effective_from, ops, status, unverified_claims)
     values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16) returning id, created_at`,
    [ctx.userId, input.planId, input.baseVersionId, ctx.origin, ctx.originClient ?? null, input.title, input.summary,
     input.rationale ?? null, input.assumptions, input.evidenceClaimIds, input.sourceIds, input.scope,
     effectiveFrom, JSON.stringify(ops), stale ? 'stale' : 'pending', JSON.stringify(input.unverifiedClaims)],
  );
  await audit(db, ctx.userId, ctx.origin === 'user' ? 'user' : ctx.origin === 'mcp' ? 'mcp' : 'ai_chat',
    'proposal.create', 'change_proposal', r.rows[0].id, { origin: ctx.origin, client: ctx.originClient });

  return {
    id: r.rows[0].id as string,
    status: (stale ? 'stale' : 'pending') as 'stale' | 'pending',
    createdAt: r.rows[0].created_at as Date,
    effectiveFrom,
    warnings,
    diff,
    before: { versionId: before.versionId, versionNo: before.versionNo },
  };
}

/**
 * Taklif ichidagi dalil va manba ID lari shu foydalanuvchiniki bo'lishi shart:
 * aks holda AI begona yoki to'qilgan UUID bilan amalni "manbali" ko'rsatadi.
 */
async function assertOwnedRefs(db: Db, userId: string, input: ProposalInput, ops: PlanOp[]) {
  const claimIds = new Set(input.evidenceClaimIds);
  for (const op of ops) {
    if (op.op === 'add_action') op.action.evidenceClaimIds.forEach((id) => claimIds.add(id));
    if (op.op === 'update_action') op.fields.evidenceClaimIds?.forEach((id) => claimIds.add(id));
  }
  const check = async (table: 'evidence_claims' | 'sources', ids: string[]) => {
    if (!ids.length) return;
    const r = await db.query(`select count(*)::int as n from ${table} where user_id=$1 and id = any($2::uuid[])`, [userId, ids]);
    if (r.rows[0].n !== ids.length) throw err.invalid(`Taklifda noma’lum ${table === 'sources' ? 'manba' : 'dalil'} havolasi bor`);
  };
  await check('evidence_claims', [...claimIds]);
  await check('sources', [...new Set(input.sourceIds)]);
}

export interface DecisionInput {
  proposalId: string;
  decision: 'accept' | 'reject';
  /** Foydalanuvchi taklifni tahrirlab qabul qilsa, shu operatsiyalar ishlatiladi. */
  editedOps?: PlanOp[];
  /** Taklifning faqat shu indeksdagi operatsiyalari (Amershi G9: qisman qabul). */
  selectedOps?: number[];
  declineReason?: string;
  declinePersistence?: 'once' | 'never_again';
  effectiveFrom?: IsoDate;
}

/**
 * Yagona yozish yo'li: REST, MCP va ichki AI shu funksiyani chaqiradi.
 * Atomar: bitta tranzaksiyada versiya yaratiladi, reja ko'rsatkichi optimistik qulf bilan almashadi.
 */
export async function decideProposal(ctx: { userId: string; timezone: string; actor: 'user' | 'ai_chat' | 'mcp' }, input: DecisionInput) {
  return tx(async (c) => {
    const p = await c.query(
      `select * from change_proposals where id = $1 and user_id = $2 for update`,
      [input.proposalId, ctx.userId],
    );
    const prop = p.rows[0];
    if (!prop) throw err.notFound('Taklif');
    if (prop.status !== 'pending') {
      throw err.conflict(`Taklif allaqachon "${prop.status}" holatida`, { status: prop.status });
    }

    if (input.decision === 'reject') {
      await c.query(
        `update change_proposals set status='rejected', decided_at=now(), decline_reason=$2, decline_persistence=$3
         where id = $1`,
        [prop.id, input.declineReason ?? null, input.declinePersistence ?? 'once'],
      );
      if (input.declinePersistence === 'never_again') {
        for (const key of patternKeys(prop.ops)) {
          await c.query(
            `insert into proposal_preferences (user_id, pattern_key, reason) values ($1,$2,$3)
             on conflict (user_id, pattern_key) do update set reason = excluded.reason`,
            [ctx.userId, key, input.declineReason ?? null],
          );
        }
      }
      await audit(c, ctx.userId, ctx.actor, 'proposal.reject', 'change_proposal', prop.id, {
        persistence: input.declinePersistence ?? 'once',
      });
      // Rad etish rejani o'zgartirmaydi.
      return { status: 'rejected' as const, planVersionId: null, appliedAs: null, warnings: [] as Warning[] };
    }

    // Reja qatorini qulflab, bazaviy versiyani tekshiramiz.
    const planRow = await c.query('select id, current_version_id from plans where id = $1 and user_id = $2 for update',
      [prop.plan_id, ctx.userId]);
    if (!planRow.rows[0]) throw err.notFound('Reja');
    const current = planRow.rows[0].current_version_id as string;
    // `stale` belgisi tranzaksiya TASHQARISIDA yoziladi (pastdagi `catch`): bu yerda yozilsa rollback o'chirib yuboradi.
    if (current !== prop.base_version_id) throw err.stalePlan(prop.base_version_id, current);

    const before = await loadSnapshot(c, prop.plan_id, prop.base_version_id);
    // Bazadagi operatsiyalar ham qayta validatsiyadan o'tadi.
    const all = planOps.parse(input.editedOps ?? prop.ops);
    if (input.selectedOps && input.selectedOps.some((i) => i >= all.length)) throw err.invalid('Tanlangan operatsiya yo‘q');
    const ops = input.selectedOps ? all.filter((_, i) => input.selectedOps!.includes(i)) : all;
    // Tanlash tahrir emas: muallif AI bo'lib qoladi, shuning uchun uning cheklovlari saqlanadi.
    const author: OpAuthor = input.editedOps ? 'user' : AUTHOR_BY_ORIGIN[prop.origin as ProposalContext['origin']];
    const capacity = await dailyCapacity(c, ctx.userId);
    const { snapshot: after, warnings } = applyOps(before, ops, { author, dailyCapacityMin: capacity });

    const today = todayIn(ctx.timezone);
    const effectiveFrom = normalizeEffectiveFrom(input.effectiveFrom ?? prop.effective_from, today);

    // `today` doirasi reja versiyasini yaratmaydi: faqat shu sanadagi sessiyalarga
    // chetlanish qo'yiladi. Ertangi va keyingi sessiyalar tegilmaydi.
    if (prop.scope === 'today') {
      const overrides = opsToOverrides(ops);
      let applied = 0;
      for (const [stableKey, override] of overrides) {
        const r = await c.query(
          `update scheduled_occurrences
              -- Bir kunda bir nechta chetlanish birlashadi (oldingisi, masalan bekor qilish, yo'qolmaydi).
              set overrides = coalesce(overrides, '{}'::jsonb) || $4::jsonb,
                  cancelled_at = case when $5::boolean then now() else cancelled_at end,
                  status = case when $5::boolean then 'skipped' else status end,
                  updated_at = now()
            where user_id = $1 and plan_id = $2 and action_stable_key = $3
              and scheduled_date = $6 and archived_at is null`,
          [ctx.userId, prop.plan_id, stableKey, JSON.stringify(override),
           override.cancelled === true, effectiveFrom],
        );
        applied += r.rowCount ?? 0;
      }
      await c.query(
        `update change_proposals
            set status='accepted', decided_at=now(), applied_as='occurrence_override', accepted_ops=$2
          where id=$1 and status='pending'`,
        [prop.id, input.selectedOps ?? null],
      );
      await audit(c, ctx.userId, ctx.actor, 'proposal.accept.today', 'scheduled_occurrence', prop.id,
        { date: effectiveFrom, actions: [...overrides.keys()], applied });
      return {
        status: 'accepted' as const, planId: prop.plan_id as string, proposalId: prop.id as string,
        planVersionId: null, appliedAs: 'occurrence_override' as const,
        effectiveFrom, warnings, regen: { inserted: 0, updated: applied, removed: 0 },
      };
    }
    // `phase_rule` bosqich qoidasini o'zgartiradi: kuchga kirish sanasi bosqich
    // boshlanishidan (o'tmishga tushmasdan) hisoblanadi.
    let versionEffectiveFrom = effectiveFrom;
    if (prop.scope === 'phase_rule') {
      const touched = new Set(
        ops.flatMap((o) => ('stableKey' in o ? [o.stableKey] : 'phaseKey' in o ? [o.phaseKey] : [])),
      );
      const phaseStarts = after.phases
        .filter((ph) => touched.has(ph.stableKey)
          || after.actions.some((a) => touched.has(a.stableKey) && a.phaseKey === ph.stableKey))
        .map((ph) => ph.startsOn)
        .filter((d): d is string => Boolean(d));
      if (phaseStarts.length) {
        versionEffectiveFrom = normalizeEffectiveFrom(phaseStarts.sort()[0]!, today);
      }
    }

    const versionId = await createVersion(c, {
      userId: ctx.userId, planId: prop.plan_id, parentVersionId: prop.base_version_id,
      author, reason: prop.summary, proposalId: prop.id, effectiveFrom: versionEffectiveFrom,
      snapshot: after,
    });

    const moved = await c.query(
      `update plans set current_version_id = $2, updated_at = now()
        where id = $1 and current_version_id = $3`,
      [prop.plan_id, versionId, prop.base_version_id],
    );
    if (moved.rowCount !== 1) throw err.stalePlan(prop.base_version_id, current);

    await c.query(
      `update change_proposals set status='accepted', decided_at=now(), resulting_version_id=$2,
              applied_as='plan_version', accepted_ops=$3 where id=$1 and status='pending'`,
      [prop.id, versionId, input.selectedOps ?? null],
    );
    const regen = await regenerateOccurrences(c, {
      userId: ctx.userId, planId: prop.plan_id, versionId, snapshot: { ...after, versionId },
      effectiveFrom: versionEffectiveFrom,
    });
    await audit(c, ctx.userId, ctx.actor, 'proposal.accept', 'plan_version', versionId,
      { proposalId: prop.id, regen, selectedOps: input.selectedOps ?? 'all' });
    return {
      status: 'accepted' as const, planId: prop.plan_id as string, proposalId: prop.id as string,
      planVersionId: versionId, appliedAs: 'plan_version' as const, effectiveFrom, warnings, regen,
    };
  }).then(async (out) => {
    // Tranzaksiyadan TASHQARIDA: boshqa kutayotgan takliflarni eskirgan deb belgilash.
    // Ichkarida qilinsa, bir vaqtda kelgan ikki tasdiq o'zaro deadlock beradi.
    //
    // Faqat reja VERSIYASI o'zgargan bo'lsa va faqat bazasi endi joriy versiyaga
    // mos kelmaydigan takliflar eskiradi:
    // - bir kunlik chetlanish (`occurrence_override`) versiyani o'zgartirmaydi,
    //   shuning uchun boshqa takliflarga umuman tegmaydi;
    // - qabul qilingandan keyin YANGI versiyaga asoslanib yaratilgan taklif ham
    //   xato eskirtirilmaydi.
    if (out.status === 'accepted' && out.appliedAs === 'plan_version') {
      await pool.query(
        `update change_proposals cp set status='stale'
           from plans pl
          where cp.plan_id = $1 and cp.id <> $2 and cp.status = 'pending'
            and pl.id = cp.plan_id
            and pl.current_version_id is distinct from cp.base_version_id`,
        [out.planId, out.proposalId],
      ).catch(() => {});
    }
    return out;
  }, async (e) => {
    if (e instanceof DomainError && e.code === 'stale_plan_version') {
      await pool.query(
        `update change_proposals set status='stale' where id=$1 and user_id=$2 and status='pending'`,
        [input.proposalId, ctx.userId],
      ).catch(() => {});
    }
    throw e;
  });
}

/** Ortga qaytarish: eski mazmun bilan YANGI versiya yaratiladi. Bajarish qaydlari tegilmaydi. */
export async function rollbackToVersion(ctx: { userId: string; timezone: string }, planId: string, targetVersionId: string) {
  return tx(async (c) => {
    const planRow = await c.query('select current_version_id from plans where id=$1 and user_id=$2 for update', [planId, ctx.userId]);
    if (!planRow.rows[0]) throw err.notFound('Reja');
    const current = planRow.rows[0].current_version_id as string;
    const target = await loadSnapshot(c, planId, targetVersionId);
    const today = todayIn(ctx.timezone);
    const versionId = await createVersion(c, {
      userId: ctx.userId, planId, parentVersionId: current, author: 'rollback',
      reason: `v${target.versionNo} mazmuniga qaytarildi`, effectiveFrom: today, snapshot: target,
    });
    const moved = await c.query('update plans set current_version_id=$2, updated_at=now() where id=$1 and current_version_id=$3',
      [planId, versionId, current]);
    if (moved.rowCount !== 1) throw err.conflict('Reja shu orada o‘zgardi, qayta urinib ko‘ring');
    const regen = await regenerateOccurrences(c, {
      userId: ctx.userId, planId, versionId, snapshot: { ...target, versionId }, effectiveFrom: today,
    });
    await audit(c, ctx.userId, 'user', 'plan.rollback', 'plan_version', versionId, { from: current, to: targetVersionId });
    return { planVersionId: versionId, regen };
  });
}

function patternKeys(ops: PlanOp[]): string[] {
  const keys = new Set<string>();
  for (const op of ops) {
    if (op.op === 'add_action') keys.add(`add:${op.action.domain}:${op.action.stableKey}`);
    else if ('stableKey' in op) keys.add(`${op.op}:${op.stableKey}`);
    else if ('phaseKey' in op) keys.add(`${op.op}:${op.phaseKey}`);
  }
  return [...keys];
}

export async function dailyCapacity(db: Db, userId: string): Promise<number | undefined> {
  const r = await db.query(
    `select value from profile_facts
      where user_id=$1 and label='daily_capacity_min' and (valid_to is null or valid_to >= current_date)
      order by updated_at desc limit 1`, [userId],
  );
  const v = Number(r.rows[0]?.value);
  return Number.isFinite(v) && v > 0 ? v : undefined;
}

export async function audit(db: Db, userId: string, actor: 'user' | 'ai_chat' | 'mcp' | 'system', action: string, entity: string, entityId: string, detail: unknown = {}) {
  await db.query(
    'insert into audit_log (user_id, actor, action, entity, entity_id, detail) values ($1,$2,$3,$4,$5,$6)',
    [userId, actor, action, entity, entityId, JSON.stringify(detail)],
  );
}
