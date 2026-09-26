import { z } from 'zod';
import { domainEnum, hhmm, isoDate, scheduleRule, stableKey } from '../domain/types.js';

export const sourceSpan = z.object({ start: z.number().int().min(0), end: z.number().int().min(0) });
export const confidenceEnum = z.enum(['from_text', 'ai_guess', 'unclear']);

export const extractedAction = z.object({
  stableKey,
  /** Amal qaysi bosqichga tegishli. Bo'lmasa — bosqichsiz (butun reja davomida). */
  phaseKey: stableKey.nullish(),
  title: z.string().min(1).max(200),
  domain: domainEnum,
  purpose: z.string().max(2000).nullish(),
  whyForYou: z.string().max(2000).nullish(),
  howSteps: z.array(z.object({ text: z.string().min(1), quantity: z.string().nullish(), note: z.string().nullish() })).default([]),
  plannedQuantity: z.record(z.string(), z.unknown()).nullish(),
  durationMin: z.number().int().min(0).max(1440).nullish(),
  equipment: z.string().max(500).nullish(),
  preparation: z.string().max(1000).nullish(),
  minimalVariant: z.string().max(500).nullish(),
  cue: z.string().max(300).nullish(),
  scheduleRule,
  sourceSpan,
  confidence: confidenceEnum,
});

export const extractedPhase = z.object({
  stableKey,
  title: z.string().min(1).max(200),
  horizon: z.enum(['long', 'mid', 'near']),
  startsOn: isoDate.nullish(),
  endsOn: isoDate.nullish(),
  objective: z.string().max(2000).nullish(),
  transitionCriterion: z.string().max(2000).nullish(),
  sourceSpan,
  confidence: confidenceEnum,
});

export const planExtraction = z.object({
  goal: z.object({
    title: z.string().min(1).max(200),
    domain: domainEnum,
    description: z.string().max(4000).nullish(),
    outcomeCriterion: z.string().max(1000).nullish(),
    sourceSpan,
    confidence: confidenceEnum,
  }).nullish(),
  constraints: z.array(z.object({
    category: z.enum(['work', 'equipment', 'preference', 'temporary', 'health', 'schedule', 'other']),
    label: z.string().min(1).max(120),
    value: z.string().min(1).max(500),
    sourceSpan, confidence: confidenceEnum,
  })).default([]),
  phases: z.array(extractedPhase).default([]),
  actions: z.array(extractedAction).default([]),
  /** Vazifaga aylanmaydigan, lekin foydali mazmun. */
  knowledge: z.array(z.object({
    title: z.string().min(1).max(120),
    body: z.string().min(1).max(8000),
    relatedActionKeys: z.array(z.string()).default([]),
    sourceSpan, confidence: confidenceEnum,
  })).default([]),
  sources: z.array(z.object({
    title: z.string().min(1).max(200),
    url: z.url().nullish(),
    claim: z.string().max(1000).nullish(),
    sourceSpan,
  })).default([]),
  reviewPoints: z.array(z.object({ on: isoDate.nullish(), note: z.string().max(500), sourceSpan })).default([]),
  openQuestions: z.array(z.string().max(500)).default([]),
});
export type PlanExtraction = z.infer<typeof planExtraction>;

export const weeklyReviewOut = z.object({
  narrative: z.string().min(1).max(4000),
  observation: z.string().max(1000).nullish(),
  suggestFollowUp: z.boolean().default(false),
});

export const chatProposalOut = z.object({
  reply: z.string().min(1).max(4000),
  proposal: z.object({
    title: z.string().min(1).max(200),
    summary: z.string().min(1).max(2000),
    rationale: z.string().max(4000).nullish(),
    assumptions: z.array(z.string().max(500)).default([]),
    scope: z.enum(['today', 'future_occurrences', 'phase_rule']).default('future_occurrences'),
    effectiveFrom: isoDate.nullish(),
    ops: z.array(z.record(z.string(), z.unknown())).default([]),
    unverifiedClaims: z.array(z.object({ claim: z.string(), reason: z.string() })).default([]),
  }).nullish(),
});

// --- Provayderga beriladigan JSON Schema (qo'lda yozilgan; zod bilan birga yuriydi) ---

const spanSchema = {
  type: 'object', additionalProperties: false,
  properties: { start: { type: 'integer' }, end: { type: 'integer' } },
  required: ['start', 'end'],
};
const confSchema = { type: 'string', enum: ['from_text', 'ai_guess', 'unclear'] };
const scheduleSchema = {
  type: 'object',
  description: "kind: daily|weekly|interval|once|date_bound. weekly uchun days (1=dushanba..7=yakshanba).",
  properties: {
    kind: { type: 'string', enum: ['daily', 'weekly', 'interval', 'once', 'date_bound'] },
    days: { type: 'array', items: { type: 'integer', minimum: 1, maximum: 7 } },
    time: { type: 'string', description: 'HH:MM' },
    everyDays: { type: 'integer' }, anchor: { type: 'string' }, on: { type: 'string' },
    slot: { type: 'string', enum: ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'] },
    windowMin: { type: 'integer' },
  },
  required: ['kind'],
};

export const planExtractionJsonSchema = {
  name: 'plan_extraction',
  description: "Matndan reja obyektlarini ajratish. Har bir obyekt asl matndagi joyini (sourceSpan) ko'rsatadi.",
  schema: {
    type: 'object',
    properties: {
      goal: {
        type: 'object',
        properties: {
          title: { type: 'string' }, domain: { type: 'string', enum: ['exercise', 'nutrition', 'sleep', 'screen', 'spiritual', 'other'] },
          description: { type: 'string' }, outcomeCriterion: { type: 'string' },
          sourceSpan: spanSchema, confidence: confSchema,
        },
        required: ['title', 'domain', 'sourceSpan', 'confidence'],
      },
      constraints: {
        type: 'array',
        items: {
          type: 'object',
          properties: {
            category: { type: 'string', enum: ['work', 'equipment', 'preference', 'temporary', 'health', 'schedule', 'other'] },
            label: { type: 'string' }, value: { type: 'string' }, sourceSpan: spanSchema, confidence: confSchema,
          },
          required: ['category', 'label', 'value', 'sourceSpan', 'confidence'],
        },
      },
      phases: {
        type: 'array',
        items: {
          type: 'object',
          properties: {
            stableKey: { type: 'string' }, title: { type: 'string' },
            horizon: { type: 'string', enum: ['long', 'mid', 'near'] },
            startsOn: { type: 'string' }, endsOn: { type: 'string' },
            objective: { type: 'string' }, transitionCriterion: { type: 'string' },
            sourceSpan: spanSchema, confidence: confSchema,
          },
          required: ['stableKey', 'title', 'horizon', 'sourceSpan', 'confidence'],
        },
      },
      actions: {
        type: 'array',
        items: {
          type: 'object',
          properties: {
            stableKey: { type: 'string' },
            phaseKey: { type: 'string', description: "Amal tegishli bosqichning stableKey'i; bilinmasa qoldirilsin." },
            title: { type: 'string' },
            domain: { type: 'string', enum: ['exercise', 'nutrition', 'sleep', 'screen', 'spiritual', 'other'] },
            purpose: { type: 'string' }, whyForYou: { type: 'string' },
            howSteps: {
              type: 'array',
              items: { type: 'object', properties: { text: { type: 'string' }, quantity: { type: 'string' }, note: { type: 'string' } }, required: ['text'] },
            },
            plannedQuantity: { type: 'object' },
            durationMin: { type: 'integer' }, equipment: { type: 'string' },
            preparation: { type: 'string' }, minimalVariant: { type: 'string' },
            cue: { type: 'string', description: "Matnda bo'lsa: amal qaysi vaziyatdan keyin bajariladi (masalan 'Nonushtadan keyin')." },
            scheduleRule: scheduleSchema, sourceSpan: spanSchema, confidence: confSchema,
          },
          required: ['stableKey', 'title', 'domain', 'scheduleRule', 'sourceSpan', 'confidence'],
        },
      },
      knowledge: {
        type: 'array',
        items: {
          type: 'object',
          properties: {
            title: { type: 'string' }, body: { type: 'string' },
            relatedActionKeys: { type: 'array', items: { type: 'string' } },
            sourceSpan: spanSchema, confidence: confSchema,
          },
          required: ['title', 'body', 'sourceSpan', 'confidence'],
        },
      },
      sources: {
        type: 'array',
        items: {
          type: 'object',
          properties: { title: { type: 'string' }, url: { type: 'string' }, claim: { type: 'string' }, sourceSpan: spanSchema },
          required: ['title', 'sourceSpan'],
        },
      },
      reviewPoints: {
        type: 'array',
        items: { type: 'object', properties: { on: { type: 'string' }, note: { type: 'string' }, sourceSpan: spanSchema }, required: ['note', 'sourceSpan'] },
      },
      openQuestions: { type: 'array', items: { type: 'string' } },
    },
    required: ['actions', 'knowledge', 'sources'],
  },
} as const;

export const weeklyReviewJsonSchema = {
  name: 'weekly_review',
  description: 'Haftalik sharh matni. Raqamlar berilgan statistikadan olinadi, qayta hisoblanmaydi.',
  schema: {
    type: 'object',
    properties: {
      narrative: { type: 'string' }, observation: { type: 'string' }, suggestFollowUp: { type: 'boolean' },
    },
    required: ['narrative'],
  },
} as const;

export const chatJsonSchema = {
  name: 'plan_patch_proposal',
  description: "Foydalanuvchiga javob va (kerak bo'lsa) reja o'zgarishi taklifi. Taklif hech qachon to'g'ridan-to'g'ri qo'llanmaydi.",
  schema: {
    type: 'object',
    properties: {
      reply: { type: 'string' },
      proposal: {
        type: 'object',
        properties: {
          title: { type: 'string' }, summary: { type: 'string' }, rationale: { type: 'string' },
          assumptions: { type: 'array', items: { type: 'string' } },
          scope: { type: 'string', enum: ['today', 'future_occurrences', 'phase_rule'] },
          effectiveFrom: { type: 'string' },
          ops: { type: 'array', items: { type: 'object' } },
          unverifiedClaims: {
            type: 'array',
            items: { type: 'object', properties: { claim: { type: 'string' }, reason: { type: 'string' } }, required: ['claim', 'reason'] },
          },
        },
        required: ['title', 'summary', 'ops'],
      },
    },
    required: ['reply'],
  },
} as const;

export { hhmm };
