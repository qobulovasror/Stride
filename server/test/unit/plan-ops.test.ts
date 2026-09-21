import { describe, expect, it } from 'vitest';
import { applyOps, detectConflicts, normalizeEffectiveFrom } from '../../src/domain/plan-ops.js';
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
