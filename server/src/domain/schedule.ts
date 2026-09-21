import { addDays, compareDate, datesBetween, isoWeekday, type IsoDate } from './dates.js';
import type { ActionDefinitionInput, PhaseInput, PlanSnapshot } from './types.js';

export interface PlannedOccurrence {
  actionStableKey: string;
  /** Barqaror identifikator: qayta generatsiya dublikat yaratmaydi. */
  occurrenceKey: string;
  date: IsoDate;
  time?: string;
  durationMin?: number;
  isRest: boolean;
}

export interface GenerateOptions {
  from: IsoDate;
  to: IsoDate;
  /** `date_bound` amallar uchun sanaga bog'langan vaqtlar: { '2026-09-21': { fajr: '05:12', ... } } */
  datedSlots?: Record<string, Partial<Record<string, string>>>;
}

/**
 * Bosqich shu sanani qamraydimi.
 * Siyosat: bosqichsiz amal doim generatsiya qilinadi (butun reja davomida takrorlanadi).
 * Tasdiqlanmagan (`draft`) bosqich esa bajariladigan sessiya yaratmaydi — qoralama
 * kelajak Bugun ro'yxatiga chiqmasligi kerak.
 */
function phaseCovers(phase: PhaseInput | undefined, date: IsoDate): boolean {
  if (!phase) return true;
  if (phase.status !== 'confirmed') return false;
  if (phase.startsOn && compareDate(date, phase.startsOn) < 0) return false;
  if (phase.endsOn && compareDate(date, phase.endsOn) > 0) return false;
  return true;
}

function matches(action: ActionDefinitionInput, date: IsoDate, opts: GenerateOptions): { time?: string } | null {
  const r = action.scheduleRule;
  switch (r.kind) {
    case 'daily':
      return { time: r.time };
    case 'weekly':
      return r.days.includes(isoWeekday(date)) ? { time: r.time } : null;
    case 'interval': {
      const delta = Math.round(
        (Date.parse(`${date}T00:00:00Z`) - Date.parse(`${r.anchor}T00:00:00Z`)) / 86400000,
      );
      return delta >= 0 && delta % r.everyDays === 0 ? { time: r.time } : null;
    }
    case 'once':
      return r.on === date ? { time: r.time } : null;
    case 'date_bound': {
      // Faqat shu sana uchun tasdiqlangan jadval bo'lsa sessiya yaratiladi.
      const t = opts.datedSlots?.[date]?.[r.slot];
      return t ? { time: t.slice(0, 5) } : null;
    }
  }
}

export function generateOccurrences(snapshot: PlanSnapshot, opts: GenerateOptions): PlannedOccurrence[] {
  const phases = new Map(snapshot.phases.map((p) => [p.stableKey, p]));
  const out: PlannedOccurrence[] = [];
  for (const date of datesBetween(opts.from, opts.to)) {
    for (const action of snapshot.actions) {
      const phase = action.phaseKey ? phases.get(action.phaseKey) : undefined;
      if (!phaseCovers(phase, date)) continue;
      const hit = matches(action, date, opts);
      if (!hit) continue;
      out.push({
        actionStableKey: action.stableKey,
        occurrenceKey: `${action.stableKey}:${date}`,
        date,
        time: hit.time,
        durationMin: action.durationMin,
        isRest: false,
      });
    }
  }
  return out;
}

/**
 * Bosqich muddati tugaganda avtomatik yuklama oshirilmaydi.
 * Sana o'tsa ham faqat "qayta ko'rib chiqish kerak" signali qaytadi.
 */
export function phasesNeedingReview(snapshot: PlanSnapshot, today: IsoDate): PhaseInput[] {
  return snapshot.phases.filter((p) => p.endsOn && compareDate(today, p.endsOn) > 0 && p.status === 'confirmed');
}

export { addDays };
