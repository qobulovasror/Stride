/**
 * Sana ishlari faqat 'YYYY-MM-DD' matnida bajariladi.
 * Sabab: Date obyekti mahalliy mintaqaga bog'lanib, kun chegarasini siljitadi.
 */
export type IsoDate = string;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function isIsoDate(s: unknown): s is IsoDate {
  return typeof s === 'string' && DATE_RE.test(s) && !Number.isNaN(Date.parse(`${s}T00:00:00Z`));
}

export function assertIsoDate(s: string): IsoDate {
  if (!isIsoDate(s)) throw new Error(`Invalid date: ${s}`);
  return s;
}

function toUtcMs(d: IsoDate): number {
  return Date.parse(`${d}T00:00:00Z`);
}

export function fromUtcMs(ms: number): IsoDate {
  return new Date(ms).toISOString().slice(0, 10);
}

export function addDays(d: IsoDate, n: number): IsoDate {
  return fromUtcMs(toUtcMs(d) + n * 86400000);
}

export function diffDays(a: IsoDate, b: IsoDate): number {
  return Math.round((toUtcMs(a) - toUtcMs(b)) / 86400000);
}

export function compareDate(a: IsoDate, b: IsoDate): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** ISO hafta kuni: 1 = dushanba … 7 = yakshanba */
export function isoWeekday(d: IsoDate): number {
  const wd = new Date(toUtcMs(d)).getUTCDay();
  return wd === 0 ? 7 : wd;
}

/** Berilgan sana tegishli ISO haftaning dushanbasi */
export function weekStart(d: IsoDate): IsoDate {
  return addDays(d, -(isoWeekday(d) - 1));
}

export function monthStart(d: IsoDate): IsoDate {
  return `${d.slice(0, 7)}-01`;
}

export function datesBetween(from: IsoDate, to: IsoDate): IsoDate[] {
  const out: IsoDate[] = [];
  for (let d = from; compareDate(d, to) <= 0; d = addDays(d, 1)) out.push(d);
  return out;
}

/** Berilgan vaqt mintaqasida 'YYYY-MM-DD' sanasi. */
export function localDate(at: Date, timezone: string): IsoDate {
  const p = new Intl.DateTimeFormat('en-CA', {
    timeZone: timezone, year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(at);
  const get = (t: string) => p.find((x) => x.type === t)!.value;
  return `${get('year')}-${get('month')}-${get('day')}`;
}

/** Berilgan vaqt mintaqasida soat (0-23) va daqiqa. */
export function localTimeParts(at: Date, timezone: string): { hour: number; minute: number } {
  const p = new Intl.DateTimeFormat('en-GB', {
    timeZone: timezone, hour: '2-digit', minute: '2-digit', hour12: false,
  }).formatToParts(at);
  const get = (t: string) => Number(p.find((x) => x.type === t)!.value);
  return { hour: get('hour') % 24, minute: get('minute') };
}

export function todayIn(timezone: string): IsoDate {
  return localDate(new Date(), timezone);
}

/** IANA vaqt mintaqasi; noto'g'ri qiymat keyin barcha sana hisobida `Intl` xatosini beradi. */
export function isValidTimezone(tz: string): boolean {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}
