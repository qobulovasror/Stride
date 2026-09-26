import { z } from 'zod';
import { pool, tx } from '../db/pool.js';
import { loadSnapshot } from '../db/plan-repo.js';
import { activateDecisions, activateImport, JSON_IMPORT_VERSION, startImport } from '../ai/import-service.js';
import { audit } from './proposal-service.js';
import { err } from './errors.js';

/** Eksportdagi har reja import formatida ham beriladi — tiklashda xuddi JSON import kabi qayta yaratiladi. */
export async function planImportsFor(userId: string) {
  const plans = await pool.query(
    `select pl.id, pl.title, pl.current_version_id, g.title as goal_title, g.domain, g.description, g.outcome_criterion
       from plans pl left join goals g on g.id = pl.goal_id
      where pl.user_id=$1 and pl.current_version_id is not null`, [userId],
  );
  const out = [];
  for (const pl of plans.rows) {
    const s = await loadSnapshot(pool, pl.id, pl.current_version_id);
    out.push({
      sourcePlanId: pl.id,
      document: {
        strideImportVersion: JSON_IMPORT_VERSION,
        goal: { title: pl.goal_title ?? pl.title, domain: pl.domain ?? s.actions[0]?.domain ?? 'other',
          description: pl.description, outcomeCriterion: pl.outcome_criterion },
        phases: s.phases, actions: s.actions.map(({ originId: _o, evidenceClaimIds: _e, ...a }) => a),
        constraints: [], knowledge: [], sources: [],
      },
    });
  }
  return out;
}

const MAX_ROWS = 20_000;
const rows = z.array(z.unknown()).max(MAX_ROWS).default([]);
export const restoreInput = z.object({
  planImports: z.array(z.object({ sourcePlanId: z.uuid(), document: z.record(z.string(), z.unknown()) })).max(50).default([]),
  occurrences: rows, completions: rows, measurements: rows, sleepSegments: rows, profileFacts: rows,
});

const ts = z.union([z.string(), z.date()]).transform((v) => (v instanceof Date ? v.toISOString() : v));
const day = z.string().regex(/^\d{4}-\d{2}-\d{2}/).transform((v) => v.slice(0, 10));
/** Qatorlar alohida tekshiriladi: buzilgan qator butun tiklashni 500 bilan to'xtatmaydi, sanab o'tkaziladi. */
const occRow = z.object({
  id: z.uuid(), plan_id: z.uuid(), action_stable_key: z.string().min(1).max(80), original_date: day, scheduled_date: day,
  scheduled_time: z.string().nullish(), duration_min: z.number().int().nullish(),
  status: z.enum(['planned', 'done', 'partial', 'skipped', 'moved', 'rest']), is_rest: z.boolean().default(false),
});
const completionRow = z.object({
  occurrence_id: z.uuid(), client_event_id: z.string().min(1).max(100), status: z.enum(['done', 'partial', 'skipped', 'rest']),
  actual_payload: z.unknown().nullish(), difficulty: z.number().int().min(1).max(5).nullish(), note: z.string().max(2000).nullish(),
  recorded_at: ts, device_id: z.string().max(80).nullish(), superseded_by: z.string().nullish(),
});
const measurementRow = z.object({
  occurrence_id: z.string().nullish(), client_event_id: z.string().min(1).max(100), metric: z.string().min(1).max(40),
  value: z.number(), unit: z.string().min(1).max(20), recorded_at: ts, source: z.string().nullish(),
});
const sleepRow = z.object({
  client_event_id: z.string().min(1).max(100), start_at: ts, end_at: ts, kind: z.enum(['main', 'post_fajr', 'nap']),
  attributed_date: day, quality: z.number().int().min(1).max(5).nullish(), note: z.string().max(500).nullish(),
});
const factRow = z.object({
  category: z.enum(['work', 'equipment', 'preference', 'temporary', 'health', 'schedule', 'other']),
  label: z.string().min(1).max(120), value: z.string().min(1).max(500),
  confidence: z.enum(['user_confirmed', 'imported', 'ai_inferred']), valid_from: day.nullish(), valid_to: day.nullish(),
  share_with_ai: z.boolean().default(true),
});

function valid<T>(schema: z.ZodType<T>, list: unknown[], skipped: { n: number }): T[] {
  const out: T[] = [];
  for (const x of list) {
    const r = schema.safeParse(x);
    if (r.success) out.push(r.data); else skipped.n++;
  }
  return out;
}

/**
 * B6: to'liq tiklash. Rejalar import orqali qayta yaratiladi; o'tgan sessiyalar va qaydlar yangi
 * rejaga (amal kaliti + asl sana bo'yicha) bog'lanadi. Qayta tiklash dublikat yaratmaydi:
 * hujjat hash, occurrence_key va client_event_id bo'yicha idempotent.
 */
export async function restoreFromExport(ctx: { userId: string; timezone: string }, raw: unknown) {
  const data = restoreInput.parse(raw);
  // Faqat bo'sh hisobga: aks holda rejalar ikkilanadi va qaydsiz "bajarilgan" sessiyalar paydo bo'ladi.
  const existing = await pool.query(
    `select (select count(*) from plans where user_id=$1)::int + (select count(*) from completion_events where user_id=$1)::int as n`,
    [ctx.userId],
  );
  if (existing.rows[0].n > 0) {
    throw err.conflict('Tiklash faqat bo‘sh hisobga qilinadi. Bu hisobda allaqachon reja yoki qayd bor.');
  }
  const skipped = { n: 0 };
  const occurrencesIn = valid(occRow, data.occurrences, skipped);
  const completionsIn = valid(completionRow, data.completions, skipped);
  const measurementsIn = valid(measurementRow, data.measurements, skipped);
  const sleepIn = valid(sleepRow, data.sleepSegments, skipped);
  const factsIn = valid(factRow, data.profileFacts, skipped);

  const planMap = new Map<string, string>();
  const failedPlans: string[] = [];
  for (const pi of data.planImports) {
    try {
      const started = await startImport({
        userId: ctx.userId, content: JSON.stringify(pi.document), mime: 'application/json', sourceLabel: 'Zaxiradan tiklash',
      });
      if (started.status === 'activated' && started.planId) {
        planMap.set(pi.sourcePlanId, started.planId);
      } else if (started.status === 'review') {
        const act = await activateImport(ctx, started.importId, activateDecisions.parse({}));
        planMap.set(pi.sourcePlanId, act.planId);
      } else {
        failedPlans.push(pi.sourcePlanId);
      }
    } catch {
      // Bitta buzilgan reja qolganlarini to'xtatmaydi — natijada aytiladi.
      failedPlans.push(pi.sourcePlanId);
    }
  }

  return tx(async (c) => {
    const occMap = new Map<string, string>();
    const withRecords = new Set(completionsIn.filter((e) => !e.superseded_by).map((e) => e.occurrence_id));
    let occurrences = 0, completions = 0, measurements = 0, sleep = 0, facts = 0;

    for (const o of occurrencesIn) {
      const oldId = o.id;
      const plan = planMap.get(o.plan_id);
      if (!plan || !withRecords.has(oldId)) continue;
      const version = (await c.query('select current_version_id from plans where id=$1 and user_id=$2', [plan, ctx.userId])).rows[0]?.current_version_id;
      if (!version) continue;
      const key = `${plan}:${o.action_stable_key}:${o.original_date}`;
      const r = await c.query(
        `insert into scheduled_occurrences (user_id, plan_id, plan_version_id, action_stable_key, occurrence_key,
                                            original_date, scheduled_date, scheduled_time, duration_min, status, is_rest)
         values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)
         on conflict (user_id, occurrence_key) do update set status = excluded.status
         returning id`,
        [ctx.userId, plan, version, o.action_stable_key, key, o.original_date, o.scheduled_date,
         o.scheduled_time ?? null, o.duration_min ?? null, o.status, o.is_rest],
      );
      occMap.set(oldId, r.rows[0].id);
      occurrences++;
    }

    for (const e of completionsIn) {
      if (e.superseded_by) continue; // faqat amaldagi qayd
      const occ = occMap.get(e.occurrence_id);
      if (!occ) continue;
      const r = await c.query(
        `insert into completion_events (user_id, occurrence_id, client_event_id, status, actual_payload, difficulty, note, recorded_at, device_id)
         values ($1,$2,$3,$4,$5,$6,$7,$8,$9) on conflict (user_id, client_event_id) do nothing`,
        [ctx.userId, occ, e.client_event_id, e.status, e.actual_payload ? JSON.stringify(e.actual_payload) : null,
         e.difficulty ?? null, e.note ?? null, e.recorded_at, e.device_id ?? null],
      );
      completions += r.rowCount ?? 0;
    }
    for (const m of measurementsIn) {
      const r = await c.query(
        `insert into measurements (user_id, occurrence_id, client_event_id, metric, value, unit, recorded_at, source)
         values ($1,$2,$3,$4,$5,$6,$7,$8) on conflict (user_id, client_event_id) do nothing`,
        [ctx.userId, occMap.get(m.occurrence_id ?? '') ?? null, m.client_event_id, m.metric, m.value, m.unit,
         m.recorded_at, ['user', 'session', 'import'].includes(m.source ?? '') ? m.source : 'import'],
      );
      measurements += r.rowCount ?? 0;
    }
    for (const s of sleepIn) {
      const r = await c.query(
        `insert into sleep_segments (user_id, client_event_id, start_at, end_at, kind, attributed_date, quality, note)
         values ($1,$2,$3,$4,$5,$6,$7,$8) on conflict (user_id, client_event_id) do nothing`,
        [ctx.userId, s.client_event_id, s.start_at, s.end_at, s.kind, s.attributed_date, s.quality ?? null, s.note ?? null],
      );
      sleep += r.rowCount ?? 0;
    }
    for (const f of factsIn) {
      const r = await c.query(
        `insert into profile_facts (user_id, category, label, value, confidence, valid_from, valid_to, share_with_ai)
         select $1,$2,$3,$4,$5,$6,$7,$8
          where not exists (select 1 from profile_facts where user_id=$1 and label=$3
                              and (value=$4 or label='daily_capacity_min'))`,
        [ctx.userId, f.category, f.label, f.value, f.confidence, f.valid_from ?? null, f.valid_to ?? null, f.share_with_ai],
      );
      facts += r.rowCount ?? 0;
    }
    if (planMap.size === 0 && completions + measurements + sleep + facts === 0) {
      throw err.invalid('Faylda tiklanadigan ma’lumot topilmadi (Stride eksporti kerak)');
    }
    await audit(c, ctx.userId, 'user', 'account.restore', 'user', ctx.userId,
      { plans: planMap.size, occurrences, completions, measurements, sleep, facts });
    return {
      plans: planMap.size, failedPlans: failedPlans.length, skippedRows: skipped.n,
      occurrences, completions, measurements, sleepSegments: sleep, profileFacts: facts,
    };
  });
}
