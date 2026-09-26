import type { PoolClient } from 'pg';
import type { Db } from './pool.js';
import { planSnapshot, type PlanSnapshot, type ActionDefinitionInput, type PhaseInput } from '../domain/types.js';
import { generateOccurrences } from '../domain/schedule.js';
import { addDays, compareDate, type IsoDate } from '../domain/dates.js';
import { err } from '../domain/errors.js';

/** Sessiyalar shu kun sonidan oldinga generatsiya qilinadi. */
export const HORIZON_DAYS = 28;

export async function loadSnapshot(db: Db, planId: string, versionId: string): Promise<PlanSnapshot> {
  const v = await db.query(
    'select id, plan_id, version_no from plan_versions where id = $1 and plan_id = $2',
    [versionId, planId],
  );
  if (!v.rows[0]) throw err.notFound('Reja versiyasi');
  const plan = await db.query('select title from plans where id = $1', [planId]);
  const phases = await db.query(
    `select stable_key, ordinal, title, horizon, starts_on, ends_on, objective, transition_criterion, status
     from phases where plan_version_id = $1 order by ordinal, stable_key`, [versionId],
  );
  const actions = await db.query(
    `select a.stable_key, p.stable_key as phase_key, a.title, a.domain, a.purpose, a.why_for_you,
            a.why_is_ai_guess, a.how_steps, a.planned_quantity, a.duration_min, a.equipment, a.preparation,
            a.constraint_note, a.minimal_variant, a.cue, a.tracked_metrics, a.schedule_rule, a.review_condition,
            a.locked_by_user, a.evidence_claim_ids, a.origin_id
     from action_definitions a left join phases p on p.id = a.phase_id
     where a.plan_version_id = $1 order by a.stable_key`, [versionId],
  );
  return planSnapshot.parse({
    planId,
    versionId,
    versionNo: v.rows[0].version_no,
    title: plan.rows[0]?.title ?? '',
    phases: phases.rows.map((r) => ({
      stableKey: r.stable_key, ordinal: r.ordinal, title: r.title, horizon: r.horizon,
      startsOn: r.starts_on ?? undefined, endsOn: r.ends_on ?? undefined,
      objective: r.objective ?? undefined, transitionCriterion: r.transition_criterion ?? undefined,
      status: r.status,
    })),
    actions: actions.rows.map((r) => ({
      stableKey: r.stable_key, phaseKey: r.phase_key ?? undefined, title: r.title, domain: r.domain,
      purpose: r.purpose ?? undefined, whyForYou: r.why_for_you ?? undefined, whyIsAiGuess: r.why_is_ai_guess,
      howSteps: r.how_steps, plannedQuantity: r.planned_quantity ?? undefined,
      durationMin: r.duration_min ?? undefined, equipment: r.equipment ?? undefined,
      preparation: r.preparation ?? undefined, constraintNote: r.constraint_note ?? undefined,
      minimalVariant: r.minimal_variant ?? undefined, cue: r.cue ?? undefined, trackedMetrics: r.tracked_metrics,
      scheduleRule: r.schedule_rule, reviewCondition: r.review_condition ?? undefined,
      lockedByUser: r.locked_by_user, evidenceClaimIds: r.evidence_claim_ids,
      originId: r.origin_id ?? undefined,
    })),
  });
}

export interface CreateVersionArgs {
  userId: string;
  planId: string;
  parentVersionId: string | null;
  author: 'user' | 'ai_chat' | 'ai_mcp' | 'import' | 'rollback';
  reason?: string;
  proposalId?: string | null;
  effectiveFrom: IsoDate;
  snapshot: Pick<PlanSnapshot, 'phases' | 'actions'>;
}

export async function createVersion(c: PoolClient, a: CreateVersionArgs): Promise<string> {
  const next = await c.query(
    'select coalesce(max(version_no), 0) + 1 as n from plan_versions where plan_id = $1', [a.planId],
  );
  const versionNo = next.rows[0].n as number;
  const ins = await c.query(
    `insert into plan_versions (plan_id, user_id, version_no, parent_version_id, author, reason, proposal_id, effective_from)
     values ($1,$2,$3,$4,$5,$6,$7,$8) returning id`,
    [a.planId, a.userId, versionNo, a.parentVersionId, a.author, a.reason ?? null, a.proposalId ?? null, a.effectiveFrom],
  );
  const versionId = ins.rows[0].id as string;

  const phaseIds = new Map<string, string>();
  for (const p of a.snapshot.phases) {
    const r = await c.query(
      `insert into phases (plan_version_id, user_id, stable_key, ordinal, title, horizon, starts_on, ends_on, objective, transition_criterion, status)
       values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) returning id`,
      [versionId, a.userId, p.stableKey, p.ordinal, p.title, p.horizon, p.startsOn ?? null, p.endsOn ?? null,
       p.objective ?? null, p.transitionCriterion ?? null, p.status],
    );
    phaseIds.set(p.stableKey, r.rows[0].id);
  }
  for (const d of a.snapshot.actions) {
    await c.query(
      `insert into action_definitions
        (plan_version_id, user_id, phase_id, stable_key, title, domain, purpose, why_for_you, why_is_ai_guess,
         how_steps, planned_quantity, duration_min, equipment, preparation, constraint_note, minimal_variant,
         tracked_metrics, schedule_rule, review_condition, locked_by_user, evidence_claim_ids, origin_id, cue)
       values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22,$23)`,
      [versionId, a.userId, d.phaseKey ? phaseIds.get(d.phaseKey) ?? null : null, d.stableKey, d.title, d.domain,
       // Bo'sh matn — maydonni tozalash (qisman tahrirda yuborilmagan maydon o'zgarmaydi).
       d.purpose || null, d.whyForYou || null, d.whyIsAiGuess, JSON.stringify(d.howSteps),
       d.plannedQuantity ? JSON.stringify(d.plannedQuantity) : null, d.durationMin ?? null, d.equipment || null,
       d.preparation || null, d.constraintNote || null, d.minimalVariant || null,
       JSON.stringify(d.trackedMetrics), JSON.stringify(d.scheduleRule), d.reviewCondition ?? null,
       d.lockedByUser, d.evidenceClaimIds, d.originId ?? null, d.cue || null],
    );
  }
  return versionId;
}

/**
 * Kuchga kirish sanasidan boshlab sessiyalarni qayta hosil qiladi.
 * - `effectiveFrom` dan oldingi sessiyalar tegilmaydi (tarix o'zgarmaydi).
 * - Qayd yozilgan sessiya o'chirilmaydi, faqat reja versiyasi yangilanadi.
 * - `occurrence_key` barqaror: qayta generatsiya dublikat yaratmaydi.
 */
export async function regenerateOccurrences(
  c: PoolClient,
  args: {
    userId: string; planId: string; versionId: string; snapshot: PlanSnapshot;
    effectiveFrom: IsoDate; horizonDays?: number;
    /** Reja tahririda `true`: rejadan chiqqan sessiyalar arxivlanadi.
     *  Ufqni uzaytirishda `false` — qamrov o'sishi hech narsani arxivlamaydi. */
    archiveStale?: boolean;
  },
): Promise<{ inserted: number; updated: number; removed: number }> {
  const to = addDays(args.effectiveFrom, args.horizonDays ?? HORIZON_DAYS);
  const slots = await loadDatedSlots(c, args.userId, args.effectiveFrom, to);
  const planned = generateOccurrences(args.snapshot, { from: args.effectiveFrom, to, datedSlots: slots });

  const keys = planned.map((p) => `${args.planId}:${p.occurrenceKey}`);
  let inserted = 0, updated = 0;
  for (const p of planned) {
    const key = `${args.planId}:${p.occurrenceKey}`;
    const r = await c.query(
      `insert into scheduled_occurrences
         (user_id, plan_id, plan_version_id, action_stable_key, occurrence_key, original_date, scheduled_date, scheduled_time, duration_min)
       values ($1,$2,$3,$4,$5,$6,$6,$7,$8)
       on conflict (user_id, occurrence_key) do update
         set plan_version_id = excluded.plan_version_id,
             duration_min    = excluded.duration_min,
             archived_at     = null,
             -- foydalanuvchi ko'chirgan sessiyaning sanasi/vaqti saqlanadi
             scheduled_time  = case when scheduled_occurrences.moved_count = 0
                                    then excluded.scheduled_time else scheduled_occurrences.scheduled_time end,
             updated_at      = now()
         where scheduled_occurrences.status = 'planned'
       returning (xmax = 0) as is_insert`,
      [args.userId, args.planId, args.versionId, p.actionStableKey, key, p.date, p.time ?? null, p.durationMin ?? null],
    );
    if (r.rows[0]?.is_insert) inserted++;
    else if (r.rowCount) updated++;
  }

  // Rejadan chiqarilgan amallarning kelajakdagi, qaydsiz sessiyalari ARXIVLANADI
  // (jismonan o'chirilmaydi): offline qurilma shu sessiyaga qayd yozgan bo'lishi mumkin.
  // Tanlov `original_date` bo'yicha: kalitlar ham asl sanadan tuziladi, shuning uchun
  // uzoqqa ko'chirilgan sessiya (asl sanasi interval tashqarisida) tegilmaydi.
  const del = args.archiveStale === false ? { rowCount: 0 } : await c.query(
    `update scheduled_occurrences o
        set archived_at = now(), updated_at = now()
      where o.user_id = $1 and o.plan_id = $2
        and o.original_date >= $3 and o.status = 'planned' and o.archived_at is null
        and not (o.occurrence_key = any($4::text[]))
        and not exists (select 1 from completion_events e where e.occurrence_id = o.id)`,
    [args.userId, args.planId, args.effectiveFrom, keys],
  );
  // Ufq qamrovi sessiya sanalaridan MUSTAQIL saqlanadi (ko'chirish yoki `once`
  // amal qamrovni sun'iy uzaytirmasligi uchun).
  await c.query(
    `update plans set generated_through = greatest(coalesce(generated_through, $2::date), $2::date)
      where id = $1`,
    [args.planId, to],
  );
  return { inserted, updated, removed: del.rowCount ?? 0 };
}

async function loadDatedSlots(c: PoolClient, userId: string, from: IsoDate, to: IsoDate) {
  const r = await c.query(
    `select on_date, fajr, dhuhr, asr, maghrib, isha from prayer_times
      where user_id = $1 and on_date between $2 and $3`, [userId, from, to],
  );
  const out: Record<string, Record<string, string>> = {};
  for (const row of r.rows) {
    const d = typeof row.on_date === 'string' ? row.on_date : String(row.on_date);
    out[d] = {};
    for (const k of ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'] as const) {
      if (row[k]) out[d]![k] = String(row[k]);
    }
  }
  return out;
}

/** Ikki snapshot orasidagi ko'rinadigan farq — UI "oldin/keyin" uchun. */
export interface SnapshotDiff {
  addedActions: ActionDefinitionInput[];
  removedActions: ActionDefinitionInput[];
  changedActions: Array<{ stableKey: string; title: string; fields: Array<{ field: string; before: unknown; after: unknown }> }>;
  addedPhases: PhaseInput[];
  removedPhases: PhaseInput[];
  changedPhases: Array<{ stableKey: string; title: string; fields: Array<{ field: string; before: unknown; after: unknown }> }>;
}

function fieldDiff(a: Record<string, unknown>, b: Record<string, unknown>) {
  const out: Array<{ field: string; before: unknown; after: unknown }> = [];
  for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) {
    if (JSON.stringify(a[k] ?? null) !== JSON.stringify(b[k] ?? null)) out.push({ field: k, before: a[k] ?? null, after: b[k] ?? null });
  }
  return out;
}

export function diffSnapshots(before: PlanSnapshot, after: PlanSnapshot): SnapshotDiff {
  const ba = new Map(before.actions.map((a) => [a.stableKey, a]));
  const aa = new Map(after.actions.map((a) => [a.stableKey, a]));
  const bp = new Map(before.phases.map((p) => [p.stableKey, p]));
  const ap = new Map(after.phases.map((p) => [p.stableKey, p]));
  return {
    addedActions: [...aa.values()].filter((x) => !ba.has(x.stableKey)),
    removedActions: [...ba.values()].filter((x) => !aa.has(x.stableKey)),
    changedActions: [...aa.values()].filter((x) => ba.has(x.stableKey))
      .map((x) => ({ stableKey: x.stableKey, title: x.title, fields: fieldDiff(ba.get(x.stableKey)!, x) }))
      .filter((x) => x.fields.length > 0),
    addedPhases: [...ap.values()].filter((x) => !bp.has(x.stableKey)),
    removedPhases: [...bp.values()].filter((x) => !ap.has(x.stableKey)),
    changedPhases: [...ap.values()].filter((x) => bp.has(x.stableKey))
      .map((x) => ({ stableKey: x.stableKey, title: x.title, fields: fieldDiff(bp.get(x.stableKey)!, x) }))
      .filter((x) => x.fields.length > 0),
  };
}

export { compareDate };
