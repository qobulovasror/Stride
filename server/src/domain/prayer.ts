const PRAYER_ORDER = ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha'] as const;

/** Kun ichida vaqtlar o'sib boradi; berilmagan vaqt tekshiruvdan o'tkazib yuboriladi. */
export function prayerOrderOk(d: Partial<Record<(typeof PRAYER_ORDER)[number], string>>): boolean {
  const times = PRAYER_ORDER.map((k) => d[k]).filter((t): t is string => Boolean(t));
  return times.every((t, i) => i === 0 || times[i - 1]! < t);
}
