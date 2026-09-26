import { addDays, compareDate, weekStart, type IsoDate } from './dates.js';
import type { ReportStatus } from './types.js';

export interface OccurrenceRecord {
  occurrenceKey: string;
  actionStableKey: string;
  actionTitle: string;
  domain: string;
  originalDate: IsoDate;
  scheduledDate: IsoDate;
  status: 'planned' | 'done' | 'partial' | 'skipped' | 'moved' | 'rest';
  isRest: boolean;
  hasRecord: boolean;
}

export type StatusCounts = Record<ReportStatus, number>;

function emptyCounts(): StatusCounts {
  return { planned: 0, done: 0, partial: 0, skipped: 0, moved: 0, rest: 0, no_record: 0 };
}

const inRange = (d: IsoDate, from: IsoDate, to: IsoDate) =>
  compareDate(d, from) >= 0 && compareDate(d, to) <= 0;

/**
 * Bitta sessiya bitta qator; davr ichida ko'pi bilan bitta bucketga tushadi.
 * - scheduledDate davrda  -> holati bo'yicha (o'tmishda qaydsiz bo'lsa `no_record`)
 * - aks holda originalDate davrda -> `moved` (davrdan chiqib ketgan)
 * Ikkala shart bir vaqtda bajarilmaydi, shu sababli ikki marta sanalmaydi.
 */
export function bucketOf(r: OccurrenceRecord, from: IsoDate, to: IsoDate, today: IsoDate): ReportStatus | null {
  if (inRange(r.scheduledDate, from, to)) {
    if (r.isRest || r.status === 'rest') return 'rest';
    if (r.status === 'done' || r.status === 'partial' || r.status === 'skipped') return r.status;
    if (r.status === 'moved') return 'moved';
    // status === 'planned'
    if (compareDate(r.scheduledDate, today) < 0) return r.hasRecord ? 'done' : 'no_record';
    return 'planned';
  }
  if (inRange(r.originalDate, from, to)) return 'moved';
  return null;
}

/** Bir yurish ikki maqsadga hissa qo'shsa ham qayd bir marta sanaladi. */
export function dedupeByOccurrence(records: OccurrenceRecord[]): OccurrenceRecord[] {
  const seen = new Set<string>();
  return records.filter((r) => (seen.has(r.occurrenceKey) ? false : (seen.add(r.occurrenceKey), true)));
}

export interface PeriodSummary {
  from: IsoDate;
  to: IsoDate;
  today: IsoDate;
  counts: StatusCounts;
  /** Davrga tegishli sessiyalar soni (har biri bir marta). */
  total: number;
  /** Qayd kutilgan sessiyalar (kelajakdagi va dam olish kunlari bundan tashqari). */
  expectedRecords: number;
  recordedCount: number;
  /** null = qayd kutiladigan sessiya yo'q, foiz ko'rsatilmaydi. */
  coveragePct: number | null;
  hasData: boolean;
  byAction: Array<{ stableKey: string; title: string; domain: string; counts: StatusCounts; total: number }>;
  notes: string[];
}

export function summarize(
  input: OccurrenceRecord[],
  from: IsoDate,
  to: IsoDate,
  today: IsoDate,
): PeriodSummary {
  // Bitta yurish ikki maqsadga hissa qo'shsa ham qayd bir marta sanaladi.
  const records = dedupeByOccurrence(input);
  const counts = emptyCounts();
  const byAction = new Map<string, { stableKey: string; title: string; domain: string; counts: StatusCounts; total: number }>();
  let total = 0;

  for (const r of records) {
    const b = bucketOf(r, from, to, today);
    if (!b) continue;
    counts[b]++;
    total++;
    const a = byAction.get(r.actionStableKey) ?? {
      stableKey: r.actionStableKey, title: r.actionTitle, domain: r.domain, counts: emptyCounts(), total: 0,
    };
    a.counts[b]++;
    a.total++;
    byAction.set(r.actionStableKey, a);
  }

  // Dam olish rejalangan bo'lsa majburiyatga qo'shilmaydi; kelajakdagi sessiya ham qayd kutmaydi.
  const expectedRecords = counts.done + counts.partial + counts.skipped + counts.no_record;
  const recordedCount = counts.done + counts.partial + counts.skipped;

  const notes: string[] = [];
  if (counts.rest > 0) notes.push('Rejalangan dam olish kunlari bajarish majburiyatiga qo‘shilmadi.');
  if (counts.moved > 0) notes.push(`${counts.moved} ta sessiya boshqa sanaga ko‘chirildi va bu davrda sanalmadi.`);
  if (counts.partial > 0) notes.push('Qisman bajarish alohida ko‘rsatilgan; u yarim bajarilgan deb hisoblanmaydi.');
  if (counts.no_record > 0) notes.push(`${counts.no_record} ta o‘tgan sessiyada qayd yo‘q.`);

  return {
    from, to, today, counts, total, expectedRecords, recordedCount,
    coveragePct: expectedRecords === 0 ? null : Math.round((recordedCount / expectedRecords) * 100),
    hasData: total > 0,
    byAction: [...byAction.values()].sort((a, b) => b.total - a.total),
    notes,
  };
}

export interface SeriesPoint { bucket: IsoDate; done: number; partial: number; skipped: number; rest: number; no_record: number }

/** Haftalik ustunlar. Bo'sh tarix uchun bo'sh massiv qaytadi — soxta grafik chizilmaydi. */
export function weeklySeries(input: OccurrenceRecord[], from: IsoDate, to: IsoDate, today: IsoDate): SeriesPoint[] {
  const map = new Map<IsoDate, SeriesPoint>();
  for (const r of dedupeByOccurrence(input)) {
    const b = bucketOf(r, from, to, today);
    if (!b || b === 'planned' || b === 'moved') continue;
    const key = weekStart(r.scheduledDate);
    const p = map.get(key) ?? { bucket: key, done: 0, partial: 0, skipped: 0, rest: 0, no_record: 0 };
    p[b]++;
    map.set(key, p);
  }
  return [...map.values()].sort((a, b) => compareDate(a.bucket, b.bucket));
}

export interface MeasurementPoint { recordedAt: string; value: number }
export interface MeasurementSeries {
  metric: string;
  unit: string;
  points: MeasurementPoint[];
  /** Nuqta kam bo'lsa trend chiqarilmaydi. */
  trendAvailable: boolean;
}

export function measurementSeries(
  metric: string, unit: string, points: MeasurementPoint[],
): MeasurementSeries {
  const sorted = [...points].sort((a, b) => a.recordedAt.localeCompare(b.recordedAt));
  return { metric, unit, points: sorted, trendAvailable: sorted.length >= 3 };
}


export interface ConsistencyWindow {
  days: number;
  /** Bajarildi + qisman. */
  completed: number;
  /** Qayd kutilgan o'tgan sessiyalar (dam, ko'chirilgan va kelajakdagilar hisobga olinmaydi). */
  expected: number;
  pct: number | null;
}

function windowOf(records: OccurrenceRecord[], today: IsoDate, days: number): ConsistencyWindow {
  const s = summarize(records, addDays(today, -(days - 1)), today, today);
  const completed = s.counts.done + s.counts.partial;
  return { days, completed, expected: s.expectedRecords, pct: s.expectedRecords ? Math.round((completed / s.expectedRecords) * 100) : null };
}

/**
 * Izchillik (BCT 2.2 / 8.3): "oxirgi 7 va 28 kunda N tadan M tasi". Ketma-ketlik (streak) emas —
 * bitta o'tkazib yuborish butun natijani nolga tushirmaydi (Lally 2010: bitta o'tkazish odatga ta'sir qilmaydi).
 */
export function consistency(records: OccurrenceRecord[], today: IsoDate) {
  const keys = [...new Map(dedupeByOccurrence(records).map((r) => [r.actionStableKey, r])).values()];
  return {
    last7: windowOf(records, today, 7),
    last28: windowOf(records, today, 28),
    byAction: keys.map((k) => {
      const own = records.filter((r) => r.actionStableKey === k.actionStableKey);
      return {
        stableKey: k.actionStableKey, title: k.actionTitle, domain: k.domain,
        last7: windowOf(own, today, 7), last28: windowOf(own, today, 28),
      };
    }).filter((a) => a.last28.expected > 0).sort((a, b) => (a.last28.pct ?? 0) - (b.last28.pct ?? 0)),
  };
}
