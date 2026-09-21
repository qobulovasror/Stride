import { z } from 'zod';
import { plannedQuantity, hhmm } from './types.js';
import { err } from './errors.js';
import type { PlanOp } from './plan-ops.js';

/**
 * Bitta sessiyaga qo'llanadigan chetlanish.
 * Bu reja ta'rifi emas: faqat ayni sanadagi sessiya ustiga qo'yiladi va
 * ertangi sessiyaga ham, reja versiyasiga ham ta'sir qilmaydi.
 */
export const occurrenceOverride = z.object({
  durationMin: z.number().int().min(0).max(1440).optional(),
  plannedQuantity: plannedQuantity.optional(),
  minimalVariant: z.string().max(500).optional(),
  scheduledTime: hhmm.optional(),
  note: z.string().max(500).optional(),
  /** Shu kungi sessiya bekor qilinadi (rejadan olib tashlanmaydi). */
  cancelled: z.boolean().optional(),
}).strict();
export type OccurrenceOverride = z.infer<typeof occurrenceOverride>;

/** `today` doirasida ruxsat etilgan maydonlar. Qolgani reja versiyasini talab qiladi. */
const ALLOWED_FIELDS = new Set(['durationMin', 'plannedQuantity', 'minimalVariant']);

/**
 * `today` doirasidagi operatsiyalarni sessiya chetlanishlariga aylantiradi.
 * Reja tuzilmasini o'zgartiradigan operatsiya (amal qo'shish/olib tashlash,
 * jadval yoki bosqich o'zgarishi) bu doirada qabul qilinmaydi — u kelajakka
 * ta'sir qiladi va yangi reja versiyasini talab qiladi.
 */
export function opsToOverrides(ops: PlanOp[]): Map<string, OccurrenceOverride> {
  const out = new Map<string, OccurrenceOverride>();
  for (const op of ops) {
    if (op.op === 'update_action') {
      const unknown = Object.keys(op.fields).filter((k) => !ALLOWED_FIELDS.has(k));
      if (unknown.length) {
        throw err.invalid(
          `"Faqat bugun" doirasida bu maydonlarni o‘zgartirib bo‘lmaydi: ${unknown.join(', ')}. `
          + 'Ular kelajakka ta’sir qiladi — "bundan keyingi takrorlar" doirasini tanlang.',
          { fields: unknown },
        );
      }
      const merged = { ...(out.get(op.stableKey) ?? {}), ...op.fields };
      out.set(op.stableKey, occurrenceOverride.parse(merged));
    } else if (op.op === 'remove_action') {
      out.set(op.stableKey, { ...(out.get(op.stableKey) ?? {}), cancelled: true });
    } else {
      throw err.invalid(
        `"Faqat bugun" doirasida "${op.op}" amali qo‘llanmaydi. `
        + 'Reja tuzilmasini o‘zgartirish uchun "bundan keyingi takrorlar" doirasini tanlang.',
        { op: op.op },
      );
    }
  }
  return out;
}

/** Sessiya ustiga chetlanishni qo'yadi (UI va statistikaga boradigan ko'rinish). */
export function mergeOverride<T extends { duration_min: number | null; scheduled_time: string | null }>(
  row: T, override: OccurrenceOverride | null,
): T & { overridden: boolean } {
  if (!override) return { ...row, overridden: false };
  return {
    ...row,
    duration_min: override.durationMin ?? row.duration_min,
    scheduled_time: override.scheduledTime ? `${override.scheduledTime}:00` : row.scheduled_time,
    overridden: true,
  };
}
