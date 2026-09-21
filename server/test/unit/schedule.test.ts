import { describe, expect, it } from 'vitest';
import { generateOccurrences, phasesNeedingReview } from '../../src/domain/schedule.js';
import type { PlanSnapshot } from '../../src/domain/types.js';

const snap: PlanSnapshot = {
  planId: '00000000-0000-0000-0000-000000000001',
  versionId: '00000000-0000-0000-0000-000000000002',
  versionNo: 1, title: 'T',
  phases: [{ stableKey: 'p1', ordinal: 0, title: 'B', horizon: 'near', startsOn: '2026-09-21', endsOn: '2026-09-25', status: 'confirmed' }],
  actions: [
    { stableKey: 'w', phaseKey: 'p1', title: 'W', domain: 'exercise', whyIsAiGuess: false, howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: false, scheduleRule: { kind: 'weekly', days: [1, 3, 5], time: '07:00' } },
    { stableKey: 'n', title: 'Namoz', domain: 'spiritual', whyIsAiGuess: false, howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: false, scheduleRule: { kind: 'date_bound', slot: 'fajr' } },
  ],
};

describe('sessiya generatsiyasi', () => {
  it('bosqich oralig‘idan tashqarida sessiya yaratilmaydi', () => {
    const occ = generateOccurrences(snap, { from: '2026-09-21', to: '2026-09-30' });
    const w = occ.filter((o) => o.actionStableKey === 'w');
    expect(w.map((o) => o.date)).toEqual(['2026-09-21', '2026-09-23', '2026-09-25']);
  });

  it('sanaga bog‘liq amal faqat jadval bor kunda yaratiladi', () => {
    const occ = generateOccurrences(snap, {
      from: '2026-09-21', to: '2026-09-23',
      datedSlots: { '2026-09-22': { fajr: '05:12' } },
    });
    const n = occ.filter((o) => o.actionStableKey === 'n');
    expect(n).toHaveLength(1);
    expect(n[0]).toMatchObject({ date: '2026-09-22', time: '05:12' });
  });

  it('qayta generatsiya bir xil barqaror kalit beradi', () => {
    const a = generateOccurrences(snap, { from: '2026-09-21', to: '2026-09-25' });
    const b = generateOccurrences(snap, { from: '2026-09-21', to: '2026-09-25' });
    expect(a.map((x) => x.occurrenceKey)).toEqual(b.map((x) => x.occurrenceKey));
  });

  it('muddati o‘tgan bosqich faqat qayta ko‘rish signalini beradi', () => {
    expect(phasesNeedingReview(snap, '2026-10-01').map((p) => p.stableKey)).toEqual(['p1']);
  });
});
