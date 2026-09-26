import { randomUUID } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool, tx } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { isoDate } from '../domain/types.js';
import { addDays, diffDays, todayIn } from '../domain/dates.js';
import { attributeSleepDate } from '../domain/sleep.js';
import { err } from '../domain/errors.js';
import { audit } from '../domain/proposal-service.js';
import { loadMeasurements, loadOccurrenceRecords, loadSleepSummary } from '../db/stats-repo.js';
import { ensureHorizon } from '../db/horizon.js';
import { measurementSeries, summarize, weeklySeries, consistency } from '../domain/stats.js';

const completionIn = z.object({
  clientEventId: z.string().min(8).max(100),
  occurrenceId: z.uuid(),
  status: z.enum(['done', 'partial', 'skipped', 'rest']),
  actualPayload: z.record(z.string(), z.unknown()).optional(),
  difficulty: z.number().int().min(1).max(5).optional(),
  note: z.string().max(2000).optional(),
  recordedAt: z.iso.datetime(),
  deviceId: z.string().max(80).optional(),
});

const measurementIn = z.object({
  clientEventId: z.string().min(8).max(100),
  occurrenceId: z.uuid().optional(),
  metric: z.string().min(1).max(40),
  value: z.number(),
  unit: z.string().min(1).max(20),
  recordedAt: z.iso.datetime(),
});

const sleepIn = z.object({
  clientEventId: z.string().min(8).max(100),
  startAt: z.iso.datetime(),
  endAt: z.iso.datetime(),
  kind: z.enum(['main', 'nap', 'post_fajr']).default('main'),
  quality: z.number().int().min(1).max(5).optional(),
  note: z.string().max(1000).optional(),
});

/**
 * Sessiyaning yagona to'liq ko'rinishi. `/v1/today` ham, `/v1/occurrences` ham
 * shu proyeksiyani qaytaradi: mijoz keshi qisqa javobdan tafsilotlarni yo'qotmasin.
 */
const OCCURRENCE_SELECT = `
  select o.id, o.occurrence_key, o.action_stable_key, o.scheduled_date,
         coalesce(nullif(o.overrides->>'scheduledTime','') || ':00', o.scheduled_time::text) as scheduled_time,
         o.status,
         coalesce((o.overrides->>'durationMin')::int, o.duration_min) as duration_min,
         o.overrides, (o.overrides is not null) as overridden, o.cancelled_at,
         o.is_rest, o.moved_count, o.has_conflict, o.plan_id,
         a.title, a.domain, a.purpose, a.why_for_you, a.why_is_ai_guess, a.how_steps,
         coalesce(o.overrides->'plannedQuantity', a.planned_quantity) as planned_quantity,
         a.equipment, a.preparation, a.constraint_note,
         coalesce(o.overrides->>'minimalVariant', a.minimal_variant) as minimal_variant, a.cue,
         a.tracked_metrics,
         a.locked_by_user, a.origin_id, a.evidence_claim_ids,
         (select json_agg(json_build_object('id', e.id, 'status', e.status, 'actualPayload', e.actual_payload,
                  'difficulty', e.difficulty, 'note', e.note, 'recordedAt', e.recorded_at))
            from completion_events e where e.occurrence_id = o.id and e.superseded_by is null) as events
    from scheduled_occurrences o
    left join action_definitions a on a.plan_version_id = o.plan_version_id and a.stable_key = o.action_stable_key`;

const MAX_RANGE_DAYS = 400;
const PULL_LIMIT = 5000;

function assertRange(from: string, to: string) {
  const days = diffDays(to, from);
  if (days < 0) throw err.invalid('`to` sanasi `from` dan oldin');
  if (days > MAX_RANGE_DAYS) throw err.invalid(`Oraliq ${MAX_RANGE_DAYS} kundan oshmasin`);
}

function validEach<T>(schema: z.ZodType<T>, items: unknown[], rejected: Array<{ clientEventId: string; reason: string }>): T[] {
  const ok: T[] = [];
  for (const item of items) {
    const r = schema.safeParse(item);
    if (r.success) { ok.push(r.data); continue; }
    const id = (item as { clientEventId?: unknown } | null)?.clientEventId;
    if (typeof id === 'string' && id) {
      rejected.push({ clientEventId: id.slice(0, 100), reason: `invalid: ${r.error.issues[0]?.path.join('.') ?? ''}` });
    }
  }
  return ok;
}

export async function recordRoutes(app: FastifyInstance) {
  app.addHook('preHandler', authHook);

  app.get('/v1/today', async (req) => {
    const p = principal(req);
    const q = z.object({ date: isoDate.optional(), planId: z.uuid().optional() }).parse(req.query);
    const date = q.date ?? todayIn(p.timezone);
    // Reja tahrirlanmasa ham sessiyalar oldinga yaratilib turadi (aylanuvchi ufq).
    await ensureHorizon(pool, { userId: p.userId, today: todayIn(p.timezone), planId: q.planId });
    const r = await pool.query(
      `${OCCURRENCE_SELECT}
        where o.user_id=$1 and o.scheduled_date=$2 and ($3::uuid is null or o.plan_id=$3)
          and o.archived_at is null
        order by o.scheduled_time nulls last, a.title`,
      [p.userId, date, q.planId ?? null],
    );
    const prayer = await pool.query('select * from prayer_times where user_id=$1 and on_date=$2', [p.userId, date]);
    return { date, occurrences: r.rows, prayerTimes: prayer.rows[0] ?? null };
  });

  app.get('/v1/occurrences', async (req) => {
    const p = principal(req);
    const q = z.object({ from: isoDate, to: isoDate, planId: z.uuid().optional() }).parse(req.query);
    assertRange(q.from, q.to);
    await ensureHorizon(pool, { userId: p.userId, today: todayIn(p.timezone), planId: q.planId });
    const r = await pool.query(
      `${OCCURRENCE_SELECT}
        where o.user_id=$1 and o.scheduled_date between $2 and $3 and ($4::uuid is null or o.plan_id=$4)
          and o.archived_at is null
        order by o.scheduled_date, o.scheduled_time nulls last`,
      [p.userId, q.from, q.to, q.planId ?? null],
    );
    return { occurrences: r.rows };
  });

  /** Ko'chirish bitta qatorning sanasini o'zgartiradi — yangi qator yaratilmaydi. */
  app.post('/v1/occurrences/:id/move', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({ toDate: isoDate, reason: z.string().max(300).optional() }).parse(req.body);
    const r = await pool.query(
      `update scheduled_occurrences set scheduled_date=$3, moved_count=moved_count+1, updated_at=now()
        where id=$1 and user_id=$2 and status='planned' returning *`,
      [id, p.userId, body.toDate],
    );
    if (!r.rows[0]) throw err.conflict('Sessiya topilmadi yoki allaqachon qayd etilgan');
    return { occurrence: r.rows[0] };
  });

  /** Amal dalillari va ularning kuchi (manba bilan / rejalash qarori / tasdiqlanmagan). */
  app.get('/v1/occurrences/:id/evidence', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `select e.id, e.claim_text, e.strength, s.title as source_title, s.url as source_url,
              s.status as source_status, s.checked_on
         from scheduled_occurrences o
         join action_definitions a on a.plan_version_id = o.plan_version_id and a.stable_key = o.action_stable_key
         join evidence_claims e on e.id = any(a.evidence_claim_ids) and e.user_id = o.user_id
         left join sources s on s.id = e.source_id and s.user_id = o.user_id
        where o.id=$1 and o.user_id=$2
        order by case e.strength when 'source_backed' then 0 when 'planning_decision' then 1 else 2 end`,
      [id, p.userId],
    );
    return { claims: r.rows };
  });

  app.post('/v1/occurrences/:id/rest', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `update scheduled_occurrences set is_rest=true, status='rest', updated_at=now()
        where id=$1 and user_id=$2 and status in ('planned', 'rest') returning *`, [id, p.userId],
    );
    if (!r.rows[0]) {
      const exists = await pool.query('select 1 from scheduled_occurrences where id=$1 and user_id=$2', [id, p.userId]);
      if (!exists.rowCount) throw err.notFound('Sessiya');
      // Qayd yozilgan sessiya dam kuniga aylantirilmaydi — bajarilgan natija yo'qolmasin.
      throw err.conflict('Sessiya allaqachon qayd etilgan');
    }
    return { occurrence: r.rows[0] };
  });

  /**
   * Offline navbatdan kelgan yozuvlar. `clientEventId` idempotentlikni ta'minlaydi:
   * qayta yuborish dublikat yaratmaydi. Zid qayd jim bosilmaydi — to'qnashuv belgilanadi.
   */
  app.post('/v1/records/sync', async (req) => {
    const p = principal(req);
    const raw = z.object({
      completions: z.array(z.unknown()).max(200).default([]),
      measurements: z.array(z.unknown()).max(500).default([]),
      sleepSegments: z.array(z.unknown()).max(100).default([]),
    }).parse(req.body);
    /** Bitta yaroqsiz yozuv butun navbatni to'smaydi — faqat o'zi rad etiladi (sxema ham yozuv bo'yicha). */
    const rejected: Array<{ clientEventId: string; reason: string }> = [];
    const body = {
      completions: validEach(completionIn, raw.completions, rejected),
      measurements: validEach(measurementIn, raw.measurements, rejected),
      sleepSegments: validEach(sleepIn, raw.sleepSegments, rejected),
    };

    return tx(async (c) => {
      const applied: string[] = [], duplicates: string[] = [];
      const conflicts: Array<{ occurrenceId: string; events: unknown[] }> = [];

      for (const e of body.completions) {
        const own = await c.query(
          'select id, archived_at from scheduled_occurrences where id=$1 and user_id=$2',
          [e.occurrenceId, p.userId],
        );
        if (!own.rows[0]) {
          rejected.push({ clientEventId: e.clientEventId, reason: 'occurrence_not_found' });
          continue;
        }
        if (own.rows[0].archived_at) {
          // Sessiya reja o'zgarishi bilan arxivlangan edi, lekin qayd kelib tushdi.
          // Qaydni jim tashlab bo'lmaydi: sessiyani tiklaymiz va to'qnashuv deb belgilaymiz.
          await c.query(
            `update scheduled_occurrences set archived_at = null, has_conflict = true, updated_at = now()
              where id = $1`, [e.occurrenceId],
          );
        }
        const ins = await c.query(
          `insert into completion_events (user_id, occurrence_id, client_event_id, status, actual_payload, difficulty, note, recorded_at, device_id)
           values ($1,$2,$3,$4,$5,$6,$7,$8,$9)
           on conflict (user_id, client_event_id) do nothing returning id`,
          [p.userId, e.occurrenceId, e.clientEventId, e.status, e.actualPayload ? JSON.stringify(e.actualPayload) : null,
           e.difficulty ?? null, e.note ?? null, e.recordedAt, e.deviceId ?? null],
        );
        if (!ins.rows[0]) { duplicates.push(e.clientEventId); continue; }
        applied.push(e.clientEventId);

        const others = await c.query(
          `select id, status, actual_payload, recorded_at, device_id, client_event_id from completion_events
            where occurrence_id=$1 and superseded_by is null order by recorded_at`, [e.occurrenceId],
        );
        if (others.rows.length > 1) {
          await c.query('update scheduled_occurrences set has_conflict=true, updated_at=now() where id=$1', [e.occurrenceId]);
          conflicts.push({ occurrenceId: e.occurrenceId, events: others.rows });
        } else {
          await c.query('update scheduled_occurrences set status=$2, updated_at=now() where id=$1', [e.occurrenceId, e.status]);
        }
      }

      for (const m of body.measurements) {
        if (m.occurrenceId) {
          const own = await c.query('select 1 from scheduled_occurrences where id=$1 and user_id=$2', [m.occurrenceId, p.userId]);
          if (!own.rows[0]) {
            rejected.push({ clientEventId: m.clientEventId, reason: 'occurrence_not_found' });
            continue;
          }
        }
        const ins = await c.query(
          `insert into measurements (user_id, occurrence_id, client_event_id, metric, value, unit, recorded_at, source)
           values ($1,$2,$3,$4,$5,$6,$7,'session') on conflict (user_id, client_event_id) do nothing returning id`,
          [p.userId, m.occurrenceId ?? null, m.clientEventId, m.metric, m.value, m.unit, m.recordedAt],
        );
        (ins.rows[0] ? applied : duplicates).push(m.clientEventId);
      }

      for (const s of body.sleepSegments) {
        const attributed = attributeSleepDate(new Date(s.startAt), new Date(s.endAt), p.timezone);
        const ins = await c.query(
          `insert into sleep_segments (user_id, client_event_id, start_at, end_at, kind, attributed_date, quality, note)
           values ($1,$2,$3,$4,$5,$6,$7,$8) on conflict (user_id, client_event_id) do nothing returning id`,
          [p.userId, s.clientEventId, s.startAt, s.endAt, s.kind, attributed, s.quality ?? null, s.note ?? null],
        );
        (ins.rows[0] ? applied : duplicates).push(s.clientEventId);
      }

      await c.query(
        `insert into sync_state (user_id, last_push_at, server_data_as_of) values ($1, now(), now())
         on conflict (user_id) do update set last_push_at=now(), server_data_as_of=now()`, [p.userId],
      );
      return { applied, duplicates, conflicts, rejected, serverDataAsOf: new Date().toISOString() };
    });
  });

  /**
   * B4: o'tgan qaydni tuzatish. Eski qayd o'chirilmaydi — yangisi bilan almashtirilgan deb belgilanadi
   * va audit izida sabab bilan qoladi. Kelajakdagi (hali bo'lmagan) sessiya tuzatilmaydi.
   */
  app.post('/v1/records/:occurrenceId/correct', async (req) => {
    const p = principal(req);
    const { occurrenceId } = z.object({ occurrenceId: z.uuid() }).parse(req.params);
    const body = z.object({
      status: z.enum(['done', 'partial', 'skipped']),
      difficulty: z.number().int().min(1).max(5).optional(),
      note: z.string().max(2000).optional(),
      reason: z.string().min(1).max(300),
    }).parse(req.body);
    return tx(async (c) => {
      const o = await c.query(
        'select id, scheduled_date, status from scheduled_occurrences where id=$1 and user_id=$2 for update', [occurrenceId, p.userId],
      );
      if (!o.rows[0]) throw err.notFound('Sessiya');
      if (String(o.rows[0].scheduled_date) > todayIn(p.timezone)) throw err.invalid('Kelajakdagi sessiyani tuzatib bo‘lmaydi');
      const prev = await c.query(
        'select id, status, note, difficulty from completion_events where occurrence_id=$1 and user_id=$2 and superseded_by is null',
        [occurrenceId, p.userId],
      );
      // Tuzatish — mavjud qaydni almashtirish; qaydsiz sessiya oddiy yo'l bilan qayd qilinadi.
      if (!prev.rowCount) throw err.conflict('Bu sessiyada qayd yo‘q — uni oddiy tarzda qayd qiling');
      const ins = await c.query(
        `insert into completion_events (user_id, occurrence_id, client_event_id, status, difficulty, note, recorded_at, device_id)
         values ($1,$2,$3,$4,$5,$6, now(), 'correction') returning id`,
        [p.userId, occurrenceId, `corr-${randomUUID()}`, body.status, body.difficulty ?? null, body.note ?? null],
      );
      const newId = ins.rows[0].id as string;
      await c.query(
        'update completion_events set superseded_by=$1 where occurrence_id=$2 and user_id=$3 and id<>$1 and superseded_by is null',
        [newId, occurrenceId, p.userId],
      );
      await c.query(
        'update scheduled_occurrences set status=$2, has_conflict=false, updated_at=now() where id=$1', [occurrenceId, body.status],
      );
      await audit(c, p.userId, 'user', 'record.correct', 'scheduled_occurrence', occurrenceId, {
        reason: body.reason, before: prev.rows.map((r) => ({ status: r.status, difficulty: r.difficulty })), after: body.status,
      });
      return { ok: true, eventId: newId };
    });
  });

  /** To'qnashgan qayddan birini tanlash — ikkinchisi tarixda qoladi. */
  app.post('/v1/records/resolve-conflict', async (req) => {
    const p = principal(req);
    const body = z.object({ occurrenceId: z.uuid(), keepEventId: z.uuid() }).parse(req.body);
    return tx(async (c) => {
      const keep = await c.query('select id, status from completion_events where id=$1 and user_id=$2 and occurrence_id=$3',
        [body.keepEventId, p.userId, body.occurrenceId]);
      if (!keep.rows[0]) throw err.notFound('Qayd');
      await c.query(
        'update completion_events set superseded_by=$1 where occurrence_id=$2 and id <> $1 and superseded_by is null',
        [body.keepEventId, body.occurrenceId],
      );
      await c.query('update scheduled_occurrences set has_conflict=false, status=$2, updated_at=now() where id=$1',
        [body.occurrenceId, keep.rows[0].status]);
      return { ok: true };
    });
  });

  app.get('/v1/sync/pull', async (req) => {
    const p = principal(req);
    const q = z.object({ since: z.iso.datetime().optional() }).parse(req.query);
    const since = q.since ?? '1970-01-01T00:00:00.000Z';
    const asOf = new Date().toISOString();
    // Bitta javob PULL_LIMIT qatordan oshmaydi (API4). Kesilsa, `nextSince` bilan davom ettiriladi —
    // `serverDataAsOf` kursor sifatida ishlatilsa qolgan qatorlar yo'qolardi.
    const plans = await pool.query('select * from plans where user_id=$1 and updated_at > $2 order by updated_at limit $3', [p.userId, since, PULL_LIMIT]);
    const occ = await pool.query('select * from scheduled_occurrences where user_id=$1 and updated_at > $2 order by updated_at limit $3', [p.userId, since, PULL_LIMIT]);
    const props = await pool.query('select id, plan_id, title, summary, status, scope, effective_from, created_at from change_proposals where user_id=$1 and created_at > $2 order by created_at limit $3', [p.userId, since, PULL_LIMIT]);
    const cuts = [
      plans.rows.length === PULL_LIMIT ? plans.rows.at(-1)!.updated_at : null,
      occ.rows.length === PULL_LIMIT ? occ.rows.at(-1)!.updated_at : null,
      props.rows.length === PULL_LIMIT ? props.rows.at(-1)!.created_at : null,
    ].filter((d): d is Date => d !== null);
    // Eng erta kesilgan joydan davom etiladi; boshqa ro'yxatlardagi takror qatorlar idempotent.
    const nextSince = cuts.length ? new Date(Math.min(...cuts.map((d) => d.getTime()))).toISOString() : null;
    await pool.query(`insert into sync_state (user_id, last_pull_at) values ($1, now())
                      on conflict (user_id) do update set last_pull_at=now()`, [p.userId]);
    return {
      serverDataAsOf: asOf, truncated: nextSince !== null, nextSince,
      plans: plans.rows, occurrences: occ.rows, proposals: props.rows,
    };
  });

  app.get('/v1/stats/summary', async (req) => {
    const p = principal(req);
    const today = todayIn(p.timezone);
    const q = z.object({
      from: isoDate.optional(), to: isoDate.optional(), planId: z.uuid().optional(),
    }).parse(req.query);
    const from = q.from ?? addDays(today, -27);
    const to = q.to ?? today;
    const records = await loadOccurrenceRecords(pool, p.userId, from, to, q.planId);
    const summary = summarize(records, from, to, today);
    const series = weeklySeries(records, from, to, today);
    const ms = await loadMeasurements(pool, p.userId, from, to);
    const sleep = await loadSleepSummary(pool, p.userId, from, to);
    // Izchillik davrdan mustaqil: har doim bugundan orqaga 7 va 28 kun.
    const recent = await loadOccurrenceRecords(pool, p.userId, addDays(today, -27), today, q.planId);
    // Maqsad va uning natija mezoni — "rejadagi" bilan "erishilgan" yonma-yon (BCT 1.6).
    const goal = q.planId
      ? (await pool.query(
          `select g.title, g.outcome_criterion, g.status from plans pl join goals g on g.id = pl.goal_id
            where pl.id=$1 and pl.user_id=$2`, [q.planId, p.userId])).rows[0] ?? null
      : null;
    return {
      summary, series, consistency: consistency(recent, today),
      goal: goal && { title: goal.title, outcomeCriterion: goal.outcome_criterion, status: goal.status },
      measurements: ms.map((m) => measurementSeries(m.metric, m.unit, m.points)),
      sleep,
      dataScope: { from, to, timezone: p.timezone, unitNote: 'Sessiya soni; qisman bajarish alohida sanaladi.' },
    };
  });
}
