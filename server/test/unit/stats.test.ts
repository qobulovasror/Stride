import { describe, expect, it } from 'vitest';
import { bucketOf, consistency, summarize, weeklySeries, type OccurrenceRecord } from '../../src/domain/stats.js';

function rec(p: Partial<OccurrenceRecord>): OccurrenceRecord {
  return {
    occurrenceKey: 'k', actionStableKey: 'a', actionTitle: 'Amal', domain: 'exercise',
    originalDate: '2026-09-21', scheduledDate: '2026-09-21', status: 'planned', isRest: false, hasRecord: false,
    ...p,
  };
}

const FROM = '2026-09-21', TO = '2026-09-27', TODAY = '2026-09-28';

describe('statistika bucketlari', () => {
  it('qaydsiz o‘tgan sessiya no_record', () => {
    expect(bucketOf(rec({}), FROM, TO, TODAY)).toBe('no_record');
  });

  it('kelajakdagi sessiya planned bo‘lib qoladi', () => {
    expect(bucketOf(rec({ scheduledDate: '2026-09-27' }), FROM, TO, '2026-09-22')).toBe('planned');
  });

  it('qisman bajarish alohida sanaladi, 0.5 ga aylanmaydi', () => {
    const s = summarize([rec({ status: 'partial', hasRecord: true })], FROM, TO, TODAY);
    expect(s.counts.partial).toBe(1);
    expect(s.counts.done).toBe(0);
  });

  it('rejalangan dam olish majburiyatga qo‘shilmaydi', () => {
    const s = summarize([rec({ status: 'rest', isRest: true })], FROM, TO, TODAY);
    expect(s.counts.rest).toBe(1);
    expect(s.expectedRecords).toBe(0);
    expect(s.coveragePct).toBeNull();
  });

  it('davrdan ko‘chib chiqqan sessiya bir marta moved sifatida sanaladi', () => {
    const moved = rec({ originalDate: '2026-09-23', scheduledDate: '2026-10-02', status: 'planned' });
    const s = summarize([moved], FROM, TO, TODAY);
    expect(s.counts.moved).toBe(1);
    expect(s.total).toBe(1);
  });

  it('davr ichida ko‘chirilgan sessiya ikki marta sanalmaydi', () => {
    const moved = rec({ originalDate: '2026-09-22', scheduledDate: '2026-09-24', status: 'done', hasRecord: true });
    const s = summarize([moved], FROM, TO, TODAY);
    expect(s.total).toBe(1);
    expect(s.counts.done).toBe(1);
    expect(s.counts.moved).toBe(0);
  });

  it('bo‘sh tarixda grafik nuqtalari yo‘q', () => {
    const s = summarize([], FROM, TO, TODAY);
    expect(s.hasData).toBe(false);
    expect(weeklySeries([], FROM, TO, TODAY)).toEqual([]);
  });

  it('4 ta sessiya: 2 bajarildi, 1 qisman, 1 qaydsiz', () => {
    const s = summarize([
      rec({ occurrenceKey: '1', status: 'done', hasRecord: true }),
      rec({ occurrenceKey: '2', scheduledDate: '2026-09-23', status: 'done', hasRecord: true }),
      rec({ occurrenceKey: '3', scheduledDate: '2026-09-25', status: 'partial', hasRecord: true }),
      rec({ occurrenceKey: '4', scheduledDate: '2026-09-27', status: 'planned' }),
    ], FROM, TO, TODAY);
    expect(s.counts).toMatchObject({ done: 2, partial: 1, no_record: 1 });
    expect(s.total).toBe(4);
    expect(s.coveragePct).toBe(75);
  });
});

describe('bir qayd ikki marta sanalmaydi', () => {
  it('takrorlangan occurrenceKey bir marta hisoblanadi', () => {
    const one = rec({ occurrenceKey: 'walk:2026-09-22', scheduledDate: '2026-09-22', status: 'done', hasRecord: true });
    // Bir yurish ikki maqsadga hissa qo'shsa, ro'yxatga ikki marta tushishi mumkin.
    const s = summarize([one, { ...one, domain: 'sleep' }], FROM, TO, TODAY);
    expect(s.total).toBe(1);
    expect(s.counts.done).toBe(1);
    expect(weeklySeries([one, { ...one }], FROM, TO, TODAY)[0]!.done).toBe(1);
  });
});

describe('izchillik (7 / 28 kun)', () => {
  it('bajarilgan va qisman / kutilgan; dam va kelajak hisobga olinmaydi; bitta o‘tkazish nolga tushirmaydi', () => {
    const today = '2026-09-28';
    const days = ['2026-09-22', '2026-09-23', '2026-09-24', '2026-09-25', '2026-09-26', '2026-09-27'];
    const recs = [
      ...days.map((d, i) => rec({
        occurrenceKey: `k${i}`, scheduledDate: d, originalDate: d,
        status: i === 2 ? 'skipped' : i === 4 ? 'partial' : 'done', hasRecord: true,
      })),
      rec({ occurrenceKey: 'rest', scheduledDate: '2026-09-21', originalDate: '2026-09-21', status: 'rest', isRest: true }),
      rec({ occurrenceKey: 'future', scheduledDate: '2026-09-28', originalDate: '2026-09-28' }),
      rec({ occurrenceKey: 'old', scheduledDate: '2026-09-10', originalDate: '2026-09-10' }),
      rec({ occurrenceKey: 'b1', actionStableKey: 'b', actionTitle: 'B', scheduledDate: '2026-09-27', originalDate: '2026-09-27' }),
    ];
    const c = consistency(recs, today);
    expect(c.last7).toMatchObject({ completed: 5, expected: 7 });
    expect(c.last28).toMatchObject({ completed: 5, expected: 8 });
    // Eng past izchillik birinchi — e'tibor talab qiladigan amal tepada.
    expect(c.byAction[0]!.stableKey).toBe('b');
    expect(c.byAction[0]!.last7.pct).toBe(0);
  });
});
