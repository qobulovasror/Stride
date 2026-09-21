import type { PoolClient } from 'pg';
import { tx, type Db } from './pool.js';
import { HORIZON_DAYS, loadSnapshot, regenerateOccurrences } from './plan-repo.js';
import { addDays, compareDate, type IsoDate } from '../domain/dates.js';

export interface EnsureHorizonResult {
  planId: string;
  from: IsoDate | null;
  to: IsoDate;
  inserted: number;
  skipped: boolean;
}

/**
 * Aylanuvchi ufq: reja tahrirlanmasa ham sessiyalar oldinga yaratilib turadi.
 *
 * Xavfsizlik shartlari:
 * - faqat mavjud eng oxirgi sessiyadan KEYINGI sanalar yaratiladi;
 * - o'tmish, qayd yozilgan va foydalanuvchi ko'chirgan sessiyalar tegilmaydi;
 * - `occurrence_key` unikal bo'lgani uchun takroriy chaqiruv dublikat bermaydi.
 */
export async function ensureHorizonForPlan(
  c: PoolClient,
  args: { userId: string; planId: string; today: IsoDate; horizonDays?: number },
): Promise<EnsureHorizonResult> {
  const horizon = args.horizonDays ?? HORIZON_DAYS;
  const target = addDays(args.today, horizon);

  const plan = await c.query(
    'select current_version_id from plans where id=$1 and user_id=$2',
    [args.planId, args.userId],
  );
  const versionId = plan.rows[0]?.current_version_id as string | undefined;
  if (!versionId) return { planId: args.planId, from: null, to: target, inserted: 0, skipped: true };

  const last = await c.query(
    `select max(scheduled_date)::text as last_date from scheduled_occurrences
      where user_id=$1 and plan_id=$2 and archived_at is null`,
    [args.userId, args.planId],
  );
  const lastDate = last.rows[0]?.last_date as string | null;
  const from: IsoDate = lastDate ? addDays(lastDate, 1) : args.today;
  if (compareDate(from, target) > 0) {
    return { planId: args.planId, from: null, to: target, inserted: 0, skipped: true };
  }

  const snapshot = await loadSnapshot(c, args.planId, versionId);
  const regen = await regenerateOccurrences(c, {
    userId: args.userId, planId: args.planId, versionId, snapshot,
    effectiveFrom: from, horizonDays: Math.max(0, diffDays(target, from)),
  });
  return { planId: args.planId, from, to: target, inserted: regen.inserted, skipped: false };
}

function diffDays(a: IsoDate, b: IsoDate): number {
  return Math.round((Date.parse(`${a}T00:00:00Z`) - Date.parse(`${b}T00:00:00Z`)) / 86400000);
}

/** Foydalanuvchining barcha faol rejalari uchun ufqni uzaytiradi. */
export async function ensureHorizon(
  db: Db, args: { userId: string; today: IsoDate; planId?: string; horizonDays?: number },
): Promise<EnsureHorizonResult[]> {
  const plans = await db.query(
    `select id from plans where user_id=$1 and current_version_id is not null
       and ($2::uuid is null or id = $2)`,
    [args.userId, args.planId ?? null],
  );
  if (!plans.rows.length) return [];
  return tx(async (c) => {
    const out: EnsureHorizonResult[] = [];
    for (const row of plans.rows) {
      out.push(await ensureHorizonForPlan(c, {
        userId: args.userId, planId: row.id as string, today: args.today, horizonDays: args.horizonDays,
      }));
    }
    return out;
  });
}
