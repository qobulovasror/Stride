import { localDate, localTimeParts, type IsoDate } from './dates.js';

/**
 * Uyqu yarim tundan o'tishi va bo'laklarga ajralishi mumkin (bomdod uchun uyg'onish).
 * Qoida: bo'lak tush (12:00) dan oldin tugasa — uyg'ongan kun sanasiga; aks holda boshlangan kun sanasiga.
 * Shu qoida butun ilovada bir xil ishlatiladi va statistikada ham shu.
 */
export function attributeSleepDate(startAt: Date, endAt: Date, timezone: string): IsoDate {
  const end = localTimeParts(endAt, timezone);
  return end.hour < 12 ? localDate(endAt, timezone) : localDate(startAt, timezone);
}

export interface SleepSegmentInput {
  startAt: Date;
  endAt: Date;
  kind: 'main' | 'nap' | 'post_fajr';
}

export function totalSleepMinutes(segments: SleepSegmentInput[]): number {
  return segments.reduce((s, x) => s + Math.max(0, Math.round((+x.endAt - +x.startAt) / 60000)), 0);
}
