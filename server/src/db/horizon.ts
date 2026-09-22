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
    'select current_version_id, generated_through::text as generated_through from plans where id=$1 and user_id=$2',
    [args.planId, args.userId],
  );
  const versionId = plan.rows[0]?.current_version_id as string | undefined;
  if (!versionId) return { planId: args.planId, from: null, to: target, inserted: 0, skipped: true };

  // Qamrov markeri sessiya sanalaridan olinmaydi: foydalanuvchi bitta sessiyani
  // uzoqqa ko'chirsa yoki rejada kelajakdagi `once` amal bo'lsa, qamrov
  // sun'iy uzaymasligi kerak.
  const coveredThrough = plan.rows[0]?.generated_through as string | null;
  const coveredNext = coveredThrough ? addDays(coveredThrough, 1) : args.today;

  // Ta'mirlash yo'li: qamrov ichida sessiyalar yetishmasa (tashqaridan o'chirilgan
  // yoki eski xatolik qoldirgan bo'shliq) ular ham idempotent to'ldiriladi.
  // `original_date` ishlatiladi — ko'chirilgan sessiya bu hisobni siljitmaydi.
  const generated = await c.query(
    `select max(original_date)::text as last_generated from scheduled_occurrences
      where user_id=$1 and plan_id=$2 and archived_at is null`,
    [args.userId, args.planId],
  );
  const lastGenerated = generated.rows[0]?.last_generated as string | null;
  const repairNext = lastGenerated ? addDays(lastGenerated, 1) : args.today;

  const earliest = compareDate(repairNext, coveredNext) < 0 ? repairNext : coveredNext;
  const from: IsoDate = compareDate(earliest, args.today) < 0 ? args.today : earliest;
  if (compareDate(from, target) > 0) {
    return { planId: args.planId, from: null, to: target, inserted: 0, skipped: true };
  }

  const snapshot = await loadSnapshot(c, args.planId, versionId);
  const regen = await regenerateOccurrences(c, {
    userId: args.userId, planId: args.planId, versionId, snapshot,
    effectiveFrom: from, horizonDays: Math.max(0, diffDays(target, from)),
    // Ufqni uzaytirish reja tahriri emas: mavjud sessiyalar arxivlanmaydi.
    archiveStale: false,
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
