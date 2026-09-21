import type { Db } from './pool.js';
import type { OccurrenceRecord } from '../domain/stats.js';
import type { IsoDate } from '../domain/dates.js';

/**
 * Davrga tegishli sessiyalar: sanasi davrda bo'lganlar VA davrdan ko'chib chiqqanlar.
 * Shu tanlov statistikaning "ikki marta sanamaslik" qoidasi bilan mos.
 */
export async function loadOccurrenceRecords(
  db: Db, userId: string, from: IsoDate, to: IsoDate, planId?: string,
): Promise<OccurrenceRecord[]> {
  const r = await db.query(
    `select o.occurrence_key, o.action_stable_key, o.original_date, o.scheduled_date, o.status, o.is_rest,
            coalesce(a.title, o.action_stable_key) as title, coalesce(a.domain, 'other') as domain,
            exists (select 1 from completion_events e where e.occurrence_id = o.id and e.superseded_by is null) as has_record
       from scheduled_occurrences o
       left join action_definitions a
              on a.plan_version_id = o.plan_version_id and a.stable_key = o.action_stable_key
      where o.user_id = $1
        and o.archived_at is null
        and ($4::uuid is null or o.plan_id = $4)
        and (o.scheduled_date between $2 and $3 or o.original_date between $2 and $3)`,
    [userId, from, to, planId ?? null],
  );
  return r.rows.map((x) => ({
    occurrenceKey: x.occurrence_key,
    actionStableKey: x.action_stable_key,
    actionTitle: x.title,
    domain: x.domain,
    originalDate: String(x.original_date) as IsoDate,
    scheduledDate: String(x.scheduled_date) as IsoDate,
    status: x.status,
    isRest: x.is_rest,
    hasRecord: x.has_record,
  }));
}

export async function loadMeasurements(db: Db, userId: string, from: IsoDate, to: IsoDate) {
  const r = await db.query(
    `select metric, unit, value, recorded_at from measurements
      where user_id=$1 and recorded_at >= $2::date and recorded_at < ($3::date + 1)
      order by metric, recorded_at`, [userId, from, to],
  );
  type MSeries = { metric: string; unit: string; points: { recordedAt: string; value: number }[] };
  const map = new Map<string, MSeries>();
  for (const row of r.rows) {
    const k = `${row.metric}|${row.unit}`;
    const e: MSeries = map.get(k) ?? { metric: row.metric, unit: row.unit, points: [] };
    e.points.push({ recordedAt: new Date(row.recorded_at).toISOString(), value: Number(row.value) });
    map.set(k, e);
  }
  return [...map.values()];
}

export async function loadSleepSummary(db: Db, userId: string, from: IsoDate, to: IsoDate) {
  const r = await db.query(
    `select attributed_date, sum(extract(epoch from (end_at - start_at)) / 60)::int as minutes, count(*)::int as segments
       from sleep_segments where user_id=$1 and attributed_date between $2 and $3
      group by attributed_date order by attributed_date`, [userId, from, to],
  );
  return r.rows.map((x) => ({ date: String(x.attributed_date) as IsoDate, minutes: x.minutes, segments: x.segments }));
}
