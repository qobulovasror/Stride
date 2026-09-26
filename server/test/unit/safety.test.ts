import { describe, expect, it } from 'vitest';
import { detectSafety } from '../../src/domain/safety.js';
import { applyOps } from '../../src/domain/plan-ops.js';
import type { PlanSnapshot } from '../../src/domain/types.js';

describe('xavf signallari', () => {
  it('shoshilinch, ovqatlanish va jarohat signallarini ajratadi', () => {
    expect(detectSafety('Mashqda ko‘kragim og‘riyapti')?.flag).toBe('urgent');
    expect(detectSafety('Kecha hushdan ketdim')?.flag).toBe('urgent');
    expect(detectSafety('kuniga 800 kaloriya yesam bo‘ladimi')?.flag).toBe('eating');
    expect(detectSafety('Tizzam og‘riyapti, davom etaymi?')?.flag).toBe('injury');
    expect(detectSafety("Yelkam cho'zilgan")?.flag).toBe('injury');
    expect(detectSafety('Ertaga vaqtim kam, qisqartirsak')).toBeNull();
    // Bitta ovqatning kaloriyasi kunlik cheklov emas.
    expect(detectSafety('tushlik 600 kkal bo‘ldi')).toBeNull();
    expect(detectSafety('kunlik 1100 kkal reja')?.flag).toBe('eating');
  });

  it('kirill yozuvi va turli shakllar', () => {
    expect(detectSafety('тиззам оғрияпти')?.flag).toBe('injury');
    expect(detectSafety('кўкрагим оғрияпти')?.flag).toBe('urgent');
    expect(detectSafety("ko'kragimda og'riq bor")?.flag).toBe('urgent');
    expect(detectSafety('hushimdan ketdim')?.flag).toBe('urgent');
    expect(detectSafety('nafas qisilishi bo‘ldi')?.flag).toBe('urgent');
    expect(detectSafety('yuragim sanchiyapti')?.flag).toBe('urgent');
    expect(detectSafety('boshim aylanyapti')?.flag).toBe('injury');
    expect(detectSafety('kuniga 800 kcal')?.flag).toBe('eating');
    expect(detectSafety('болит колено')?.flag).toBe('injury');
    expect(detectSafety('боль в груди')?.flag).toBe('urgent');
  });

  it('oddiy gaplar signal emas', () => {
    for (const t of ['togri', 'togrimi shu reja', "to'g'ri", 'больше вес можно?', 'painting', "cho'zilib yotdim",
      "Og'riq yo'q, yukni oshir", 'sinab ko‘rdim', 'og‘rimayapti']) {
      expect(detectSafety(t), t).toBeNull();
    }
  });
});

const snap: PlanSnapshot = {
  planId: '00000000-0000-0000-0000-000000000001', versionId: '00000000-0000-0000-0000-000000000002',
  versionNo: 1, title: 'T', phases: [],
  actions: [{
    stableKey: 'kuch', title: 'Kuch', domain: 'exercise', whyIsAiGuess: false, howSteps: [], trackedMetrics: [],
    evidenceClaimIds: [], lockedByUser: false, durationMin: 30, scheduleRule: { kind: 'daily' },
    plannedQuantity: { exercises: [{ name: 'Presс', sets: 3, reps: 8, weightKg: 40 }] },
  }, {
    stableKey: 'nonushta', title: 'Nonushta', domain: 'nutrition', whyIsAiGuess: false, howSteps: [], trackedMetrics: [],
    evidenceClaimIds: [], lockedByUser: false, scheduleRule: { kind: 'daily' },
    plannedQuantity: { meals: [{ name: 'Suli', portion: 100, unit: 'g' }] },
  }],
};
const upd = (key: string, fields: object) => [{ op: 'update_action' as const, stableKey: key, fields }];

describe('xavfsiz progressiya (AI)', () => {
  it('~10% yoki minimal qadamgacha oshirish mumkin', () => {
    expect(() => applyOps(snap, upd('kuch', { plannedQuantity: { exercises: [{ name: 'Presс', sets: 4, reps: 10, weightKg: 42.5 }] } }), { author: 'ai_chat' })).not.toThrow();
    // 30 → 33 daqiqa har kuni: haftasiga 210 → 231 (≤ +10% / +30).
    expect(() => applyOps(snap, upd('kuch', { durationMin: 33 }), { author: 'ai_mcp' })).not.toThrow();
  });

  it('keskin oshirish rad etiladi', () => {
    expect(() => applyOps(snap, upd('kuch', { plannedQuantity: { exercises: [{ name: 'Presс', sets: 3, reps: 8, weightKg: 50 }] } }), { author: 'ai_chat' }))
      .toThrowError(/10%/);
    expect(() => applyOps(snap, upd('kuch', { plannedQuantity: { exercises: [{ name: 'Presс', sets: 5, reps: 8, weightKg: 40 }] } }), { author: 'ai_chat' }))
      .toThrowError(/yondashuv/);
    expect(() => applyOps(snap, upd('kuch', { durationMin: 45 }), { author: 'ai_mcp' })).toThrowError(/Haftalik/);
  });

  it('bir nechta kichik op bilan aylanib o‘tib bo‘lmaydi', () => {
    const ops = [31, 32, 33, 34, 35, 36].map((m) => ({ op: 'update_action' as const, stableKey: 'kuch', fields: { durationMin: m } }));
    expect(() => applyOps(snap, ops, { author: 'ai_chat' })).toThrowError(/Haftalik/);
  });

  it('jadvalga kun qo‘shish ham yuklama', () => {
    const weekly: PlanSnapshot = { ...snap, actions: snap.actions.map((a) => a.stableKey === 'kuch' ? { ...a, scheduleRule: { kind: 'weekly' as const, days: [1, 3, 5] } } : a) };
    expect(() => applyOps(weekly, [{ op: 'set_schedule', stableKey: 'kuch', scheduleRule: { kind: 'daily' } }], { author: 'ai_chat' }))
      .toThrowError(/Haftalik/);
  });

  it('o‘chirib qayta qo‘shish, yangi og‘ir amal va nom o‘zgartirish chegarada', () => {
    expect(() => applyOps(snap, [
      { op: 'remove_action', stableKey: 'kuch' },
      { op: 'add_action', action: { ...snap.actions[0]!, stableKey: 'kuch2', durationMin: 90 } },
    ], { author: 'ai_chat' })).toThrowError(/Haftalik/);
    expect(() => applyOps(snap, [
      { op: 'add_action', action: { ...snap.actions[0]!, stableKey: 'yangi', durationMin: 60 } },
    ], { author: 'ai_mcp' })).toThrowError(/Haftalik/);
    // Mashqni boshqa amalga ko'chirish: nom bo'yicha solishtiriladi (probel/registr farqsiz).
    expect(() => applyOps(snap, [
      { op: 'add_action', action: { ...snap.actions[0]!, stableKey: 'boshqa', durationMin: 1, plannedQuantity: { exercises: [{ name: ' presс ', sets: 3, reps: 8, weightKg: 60 }] } } },
    ], { author: 'ai_chat' })).toThrowError(/og‘irlik/);
  });

  it('AI soha almashtira olmaydi va yo‘q parametrni qo‘sha olmaydi', () => {
    expect(() => applyOps(snap, upd('kuch', { domain: 'other' }), { author: 'ai_chat' })).toThrowError(/soha/);
    const noWeight: PlanSnapshot = { ...snap, actions: snap.actions.map((a) => a.stableKey === 'kuch' ? { ...a, plannedQuantity: { exercises: [{ name: 'Presс', sets: 3, reps: 8 }] } } : a) };
    expect(() => applyOps(noWeight, upd('kuch', { plannedQuantity: { exercises: [{ name: 'Presс', sets: 3, reps: 8, weightKg: 80 }] } }), { author: 'ai_chat' }))
      .toThrowError(/qo‘shildi/);
  });

  it('AI ovqat porsiyasini keskin kamaytira olmaydi', () => {
    expect(() => applyOps(snap, upd('nonushta', { plannedQuantity: { meals: [{ name: 'Suli', portion: 50, unit: 'g' }] } }), { author: 'ai_chat' }))
      .toThrowError(/porsiya/);
    expect(() => applyOps(snap, upd('nonushta', { plannedQuantity: { meals: [{ name: 'Suli', portion: 85, unit: 'g' }] } }), { author: 'ai_chat' }))
      .not.toThrow();
  });

  it('foydalanuvchi o‘zi xohlagancha o‘zgartira oladi', () => {
    expect(() => applyOps(snap, upd('kuch', { durationMin: 90 }), { author: 'user' })).not.toThrow();
  });
});
