import { describe, expect, it } from 'vitest';
import { applyOps, detectConflicts, normalizeEffectiveFrom, planOps } from '../../src/domain/plan-ops.js';
import type { PlanSnapshot } from '../../src/domain/types.js';

const base: PlanSnapshot = {
  planId: '00000000-0000-0000-0000-000000000001',
  versionId: '00000000-0000-0000-0000-000000000002',
  versionNo: 1, title: 'Test',
  phases: [{ stableKey: 'p1', ordinal: 0, title: 'Bosqich', horizon: 'near', status: 'confirmed' }],
  actions: [
    {
      stableKey: 'mashq', phaseKey: 'p1', title: 'Mashq', domain: 'exercise', whyIsAiGuess: false,
      howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: false,
      durationMin: 30, scheduleRule: { kind: 'weekly', days: [1], time: '07:00' },
    },
    {
      stableKey: 'namoz', phaseKey: 'p1', title: 'Namoz', domain: 'spiritual', whyIsAiGuess: false,
      howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: false,
      plannedQuantity: { count: 2 }, scheduleRule: { kind: 'daily' },
    },
    {
      stableKey: 'qulf', phaseKey: 'p1', title: 'Qulflangan', domain: 'other', whyIsAiGuess: false,
      howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: true,
      scheduleRule: { kind: 'daily' },
    },
  ],
};

describe('reja operatsiyalari', () => {
  it('foydalanuvchi qulflangan amalni o‘zgartira oladi', () => {
    const r = applyOps(base, [{ op: 'update_action', stableKey: 'qulf', fields: { title: 'Yangi' } }], { author: 'user' });
    expect(r.snapshot.actions.find((a) => a.stableKey === 'qulf')!.title).toBe('Yangi');
  });

  it('AI qulflangan amalni o‘zgartira olmaydi', () => {
    expect(() => applyOps(base, [{ op: 'update_action', stableKey: 'qulf', fields: { title: 'X' } }], { author: 'ai_chat' }))
      .toThrowError(/qulflangan/i);
  });

  it('AI ma’naviy amal yuklamasini oshira olmaydi', () => {
    expect(() => applyOps(base, [{ op: 'update_action', stableKey: 'namoz', fields: { plannedQuantity: { count: 10 } } }], { author: 'ai_mcp' }))
      .toThrowError(/Ma’naviy/);
  });

  it('foydalanuvchi ma’naviy amalni o‘zi o‘zgartiradi', () => {
    const r = applyOps(base, [{ op: 'update_action', stableKey: 'namoz', fields: { plannedQuantity: { count: 10 } } }], { author: 'user' });
    expect(r.snapshot.actions.find((a) => a.stableKey === 'namoz')!.plannedQuantity).toEqual({ count: 10 });
  });

  it('noma’lum amalni o‘zgartirish xato', () => {
    expect(() => applyOps(base, [{ op: 'update_action', stableKey: 'yoq', fields: {} }], { author: 'user' }))
      .toThrowError(/topilmadi/);
  });

  it('vaqt to‘qnashuvi ogohlantirish beradi, jim tuzatilmaydi', () => {
    const r = applyOps(base, [{
      op: 'add_action',
      action: {
        stableKey: 'yangi', phaseKey: 'p1', title: 'Yangi', domain: 'other', whyIsAiGuess: false,
        howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: false,
        durationMin: 30, scheduleRule: { kind: 'weekly', days: [1], time: '07:15' },
      },
    }], { author: 'user' });
    expect(r.warnings.some((w) => w.code === 'time_overlap')).toBe(true);
    expect(r.snapshot.actions).toHaveLength(4);
  });

  it('kunlik sig‘imdan oshish ko‘rsatiladi', () => {
    const w = detectConflicts(base, 20);
    expect(w.some((x) => x.code === 'capacity_exceeded')).toBe(true);
  });

  it('kuchga kirish sanasi o‘tmishga tushmaydi', () => {
    expect(normalizeEffectiveFrom('2020-01-01', '2026-09-21')).toBe('2026-09-21');
    expect(normalizeEffectiveFrom('2026-10-01', '2026-09-21')).toBe('2026-10-01');
  });
});

/** Qisman tahrir berilmagan maydonlarni tozalab ketmasligi kerak. */
describe('update_action faqat berilgan maydonni o‘zgartiradi', () => {
  const withSteps: PlanSnapshot = {
    ...base,
    actions: [{
      ...base.actions[0]!,
      howSteps: [{ text: 'Isinish', quantity: '3 daqiqa' }],
      trackedMetrics: [{ key: 'reps', label: 'Takror', unit: 'marta', kind: 'number' }],
      plannedQuantity: { minutes: 30 },
      minimalVariant: 'Qisqa variant',
    }],
  };

  it('durationMin tahriri howSteps va trackedMetrics ni saqlaydi', () => {
    const parsed = planOps.parse([{ op: 'update_action', stableKey: 'mashq', fields: { durationMin: 10 } }]);
    // Sxema yo'q maydonlarga default qo'ymasligi kerak.
    expect(Object.keys((parsed[0] as { fields: Record<string, unknown> }).fields)).toEqual(['durationMin']);

    const r = applyOps(withSteps, parsed, { author: 'user' });
    const a = r.snapshot.actions.find((x) => x.stableKey === 'mashq')!;
    expect(a.durationMin).toBe(10);
    expect(a.howSteps).toHaveLength(1);
    expect(a.trackedMetrics).toHaveLength(1);
    expect(a.minimalVariant).toBe('Qisqa variant');
    expect(a.plannedQuantity).toEqual({ minutes: 30 });
  });

  it('qulflangan bayroq tasodifan tushib qolmaydi', () => {
    const locked: PlanSnapshot = { ...withSteps, actions: [{ ...withSteps.actions[0]!, lockedByUser: true }] };
    const parsed = planOps.parse([{ op: 'update_action', stableKey: 'mashq', fields: { title: 'Yangi nom' } }]);
    const r = applyOps(locked, parsed, { author: 'user' });
    expect(r.snapshot.actions[0]!.lockedByUser).toBe(true);
  });

  it('originId operatsiya orqali o‘zgartirilmaydi', () => {
    const withOrigin: PlanSnapshot = {
      ...withSteps,
      actions: [{ ...withSteps.actions[0]!, originId: '11111111-1111-1111-1111-111111111111' }],
    };
    const parsed = planOps.parse([
      { op: 'update_action', stableKey: 'mashq', fields: { durationMin: 12, originId: null } },
    ]);
    const r = applyOps(withOrigin, parsed, { author: 'ai_chat' });
    expect(r.snapshot.actions[0]!.originId).toBe('11111111-1111-1111-1111-111111111111');
  });
});
