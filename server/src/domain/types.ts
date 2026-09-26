import { z } from 'zod';
import { isIsoDate } from './dates.js';

export const isoDate = z.string().refine(isIsoDate, 'YYYY-MM-DD kutilgan');
export const hhmm = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'HH:MM kutilgan');
/** Reja versiyalari orasida obyektni bog'lab turadigan kalit. */
export const stableKey = z.string().min(1).max(80).regex(/^[a-z0-9][a-z0-9_.-]*$/i, 'harf/raqam/-/_/. ruxsat');

export const domainEnum = z.enum(['exercise', 'nutrition', 'sleep', 'screen', 'spiritual', 'other']);
export type ActionDomain = z.infer<typeof domainEnum>;

export const goalStatusEnum = z.enum(['forming', 'developing', 'maintaining', 'paused', 'finished']);
export const horizonEnum = z.enum(['long', 'mid', 'near']);
export const occurrenceStatusEnum = z.enum(['planned', 'done', 'partial', 'skipped', 'moved', 'rest']);
/** `no_record` saqlanmaydi — o'tmishdagi qaydsiz sessiyadan hosil qilinadi. */
export const reportStatusEnum = z.enum([...occurrenceStatusEnum.options, 'no_record']);
export type ReportStatus = z.infer<typeof reportStatusEnum>;

export const scheduleRule = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('daily'), time: hhmm.optional(), windowMin: z.number().int().min(0).max(1440).optional() }),
  z.object({
    kind: z.literal('weekly'),
    days: z.array(z.number().int().min(1).max(7)).min(1).max(7),
    time: hhmm.optional(),
    windowMin: z.number().int().min(0).max(1440).optional(),
  }),
  z.object({
    kind: z.literal('interval'),
    everyDays: z.number().int().min(1).max(365),
    anchor: isoDate,
    time: hhmm.optional(),
    windowMin: z.number().int().min(0).max(1440).optional(),
  }),
  z.object({ kind: z.literal('once'), on: isoDate, time: hhmm.optional() }),
  /** Sanaga bog'liq tashqi jadval (masalan namoz vaqtlari). Sessiya faqat shu jadval bo'lsa yaratiladi. */
  z.object({ kind: z.literal('date_bound'), slot: z.enum(['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) }),
]);
export type ScheduleRule = z.infer<typeof scheduleRule>;

export const howStep = z.object({
  text: z.string().min(1),
  quantity: z.string().optional(),
  note: z.string().optional(),
});

export const trackedMetric = z.object({
  key: z.string().min(1).max(40),
  label: z.string().min(1),
  unit: z.string().min(1).max(20),
  kind: z.enum(['number', 'duration_min', 'time', 'rating', 'text']),
});

/** Rejadagi miqdor. Haqiqiy natija bu yerda emas — `completion_events.actual_payload` da. */
export const plannedQuantity = z.object({
  exercises: z.array(z.object({
    name: z.string().min(1),
    sets: z.number().int().min(1).max(20).optional(),
    reps: z.number().int().min(1).max(500).optional(),
    weightKg: z.number().min(0).max(500).optional(),
    restSec: z.number().int().min(0).max(1800).optional(),
  })).optional(),
  meals: z.array(z.object({
    name: z.string().min(1), portion: z.number().min(0).optional(), unit: z.string().optional(),
  })).optional(),
  sleep: z.object({
    targetHours: z.number().min(0).max(24).optional(),
    bedtime: hhmm.optional(),
    wakeTime: hhmm.optional(),
  }).optional(),
  count: z.number().int().min(0).max(100000).optional(),
  minutes: z.number().int().min(0).max(1440).optional(),
}).strict().partial();
export type PlannedQuantity = z.infer<typeof plannedQuantity>;

/**
 * Amal maydonlari — DEFAULT QIYMATSIZ.
 * Qisman tahrir (`update_action.fields`) shu sxemadan quriladi: aks holda zod
 * yo'q maydonlarga default qo'yib yuboradi va bitta maydon tahriri qolganlarini
 * (masalan `howSteps`) jimgina tozalab ketadi.
 */
const actionFields = z.object({
  phaseKey: stableKey.optional(),
  title: z.string().min(1).max(200),
  domain: domainEnum,
  purpose: z.string().max(2000).optional(),
  whyForYou: z.string().max(2000).optional(),
  whyIsAiGuess: z.boolean(),
  howSteps: z.array(howStep),
  plannedQuantity: plannedQuantity.optional(),
  durationMin: z.number().int().min(0).max(1440).optional(),
  equipment: z.string().max(500).optional(),
  preparation: z.string().max(1000).optional(),
  constraintNote: z.string().max(1000).optional(),
  minimalVariant: z.string().max(500).optional(),
  /** "Agar–unda" signali: amal qaysi odat/vaziyatdan keyin bajariladi (masalan "Nonushtadan keyin"). */
  cue: z.string().max(300).optional(),
  trackedMetrics: z.array(trackedMetric),
  scheduleRule,
  reviewCondition: z.string().max(500).optional(),
  lockedByUser: z.boolean(),
  /**
   * Amalning kelib chiqishi (import parchasi, suhbat, foydalanuvchi).
   * Versiyalar orasida ko'chib yuradi; operatsiyalar orqali o'zgartirilmaydi.
   */
  originId: z.uuid().nullish(),
  evidenceClaimIds: z.array(z.uuid()),
});

/** Yangi amal yaratishda ishlatiladigan sxema — bu yerda defaultlar o'rinli. */
export const actionDefinitionInput = actionFields.extend({
  stableKey,
  whyIsAiGuess: z.boolean().default(false),
  howSteps: z.array(howStep).default([]),
  trackedMetrics: z.array(trackedMetric).default([]),
  lockedByUser: z.boolean().default(false),
  evidenceClaimIds: z.array(z.uuid()).default([]),
});

/** `update_action` uchun: faqat berilgan maydonlar o'zgaradi, boshqasi tegilmaydi. */
export const actionPatchFields = actionFields.partial().omit({ originId: true });
export type ActionPatchFields = z.infer<typeof actionPatchFields>;

export type ActionDefinitionInput = z.infer<typeof actionDefinitionInput>;

export const phaseInput = z.object({
  stableKey,
  ordinal: z.number().int().min(0).max(999).default(0),
  title: z.string().min(1).max(200),
  horizon: horizonEnum,
  startsOn: isoDate.optional(),
  endsOn: isoDate.optional(),
  objective: z.string().max(2000).optional(),
  transitionCriterion: z.string().max(2000).optional(),
  status: z.enum(['draft', 'confirmed']).default('draft'),
});
export type PhaseInput = z.infer<typeof phaseInput>;

/** Bitta reja versiyasining to'liq mazmuni. Versiyalash shu snapshot ustida ishlaydi. */
export const planSnapshot = z.object({
  planId: z.uuid(),
  versionId: z.uuid(),
  versionNo: z.number().int(),
  title: z.string(),
  phases: z.array(phaseInput),
  actions: z.array(actionDefinitionInput),
});
export type PlanSnapshot = z.infer<typeof planSnapshot>;

export const goalInput = z.object({
  title: z.string().min(1).max(200),
  description: z.string().max(4000).optional(),
  domain: domainEnum,
  status: goalStatusEnum.default('forming'),
  priority: z.number().int().min(1).max(5).default(3),
  baseline: z.string().max(1000).optional(),
  outcomeCriterion: z.string().max(1000).optional(),
  commitment: z.enum(['fixed', 'flexible']).default('flexible'),
});
export type GoalInput = z.infer<typeof goalInput>;
