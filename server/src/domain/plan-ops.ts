import { z } from 'zod';
import {
  actionDefinitionInput, actionPatchFields, phaseInput, scheduleRule, stableKey,
  type ActionDefinitionInput, type PlanSnapshot,
} from './types.js';
import { err } from './errors.js';
import { addDays, compareDate, isoWeekday, type IsoDate } from './dates.js';

/** Reja ustidagi atomik o'zgarishlar. Uchala kirish yo'li shu ro'yxatdan foydalanadi. */
export const planOp = z.discriminatedUnion('op', [
  z.object({ op: z.literal('add_phase'), phase: phaseInput }),
  z.object({ op: z.literal('update_phase'), phaseKey: stableKey, fields: phaseInput.partial().omit({ stableKey: true }) }),
  z.object({ op: z.literal('remove_phase'), phaseKey: stableKey }),
  z.object({ op: z.literal('add_action'), action: actionDefinitionInput.omit({ originId: true }) }),
  z.object({
    op: z.literal('update_action'),
    stableKey,
    // Defaultsiz qisman sxema: faqat ataylab berilgan maydonlar o'zgaradi.
    // `originId` tashqarida — kelib chiqishni AI ham, qo'lda tahrir ham o'zgartirmaydi.
    fields: actionPatchFields,
  }),
  z.object({ op: z.literal('remove_action'), stableKey, reason: z.string().max(500).optional() }),
  z.object({ op: z.literal('set_schedule'), stableKey, scheduleRule }),
]);
export type PlanOp = z.infer<typeof planOp>;
export const planOps = z.array(planOp).min(1).max(100);

export type OpAuthor = 'user' | 'ai_chat' | 'ai_mcp' | 'import' | 'rollback';

export interface ApplyContext {
  author: OpAuthor;
  /** Kunlik vaqt budjeti (daqiqa). Profil faktidan keladi; yo'q bo'lsa to'qnashuv ogohlantirilmaydi. */
  dailyCapacityMin?: number;
}

export interface Warning {
  code: string;
  message: string;
  detail?: unknown;
}

const AI_AUTHORS: OpAuthor[] = ['ai_chat', 'ai_mcp', 'import'];
/** Til modeli yozgan operatsiyalar (import foydalanuvchining o'z matnidan). */
const LLM_AUTHORS: OpAuthor[] = ['ai_chat', 'ai_mcp'];

const SPIRITUAL_LOCK_MSG = 'Ma’naviy amal yuklamasini AI o‘zi oshira olmaydi; foydalanuvchi o‘zi kiritadi';

/**
 * Ma'naviy amalda AI yuklamani o'zi oshira olmaydi (boshqa sohaning algoritmi ko'chirilmaydi).
 * Jadval va soha almashtirish ham yuklama: aks holda `set_schedule` yoki domenni
 * o'zgartirish orqali cheklov aylanib o'tiladi.
 */
function blocksSpiritualLoadChange(author: OpAuthor, domain: string, fields: Record<string, unknown>): boolean {
  if (!AI_AUTHORS.includes(author)) return false;
  if (domain !== 'spiritual' && fields.domain !== 'spiritual') return false;
  return ['plannedQuantity', 'durationMin', 'scheduleRule', 'domain'].some((k) => k in fields);
}

const norm = (name: string) => name.trim().toLowerCase().replace(/\s+/g, ' ');

/** Haftadagi sessiyalar soni (jadval yuklamasi). */
function sessionsPerWeek(r: ActionDefinitionInput['scheduleRule']): number {
  switch (r.kind) {
    case 'daily': return 7;
    case 'weekly': return r.days.length;
    case 'interval': return 7 / r.everyDays;
    case 'once': return 1;
    case 'date_bound': return 7;
  }
}

/** Mashq sohasidagi haftalik daqiqalar: davomiylik × haftadagi sessiyalar. */
function weeklyExerciseMin(s: PlanSnapshot): number {
  return s.actions
    .filter((a) => a.domain === 'exercise')
    .reduce((sum, a) => sum + (a.durationMin ?? 0) * sessionsPerWeek(a.scheduleRule), 0);
}

type Load = { sets?: number; reps?: number; weightKg?: number };
/** Nomi bo'yicha (butun reja bo'ylab) eng katta qiymatlar — nomni boshqa amalga ko'chirish yordam bermaydi. */
function exerciseLoads(s: PlanSnapshot): Map<string, Load> {
  const out = new Map<string, Load>();
  for (const a of s.actions) {
    for (const e of a.plannedQuantity?.exercises ?? []) {
      const cur = out.get(norm(e.name)) ?? {};
      const max = (x?: number, y?: number) => (x === undefined ? y : y === undefined ? x : Math.max(x, y));
      out.set(norm(e.name), { sets: max(cur.sets, e.sets), reps: max(cur.reps, e.reps), weightKg: max(cur.weightKg, e.weightKg) });
    }
  }
  return out;
}

function mealPortions(s: PlanSnapshot): Map<string, number> {
  const out = new Map<string, number>();
  for (const a of s.actions) {
    for (const m of a.plannedQuantity?.meals ?? []) {
      if (m.portion !== undefined) out.set(norm(m.name), Math.max(out.get(norm(m.name)) ?? 0, m.portion));
    }
  }
  return out;
}

/**
 * Xavfsiz progressiya: butun taklif qo'llangandan keyin ASL reja bilan solishtiriladi —
 * bir nechta kichik op, jadvalga kun qo'shish, amalni o'chirib qayta qo'shish yoki mashqni
 * boshqa amalga ko'chirish chegarani aylanib o'tolmaydi.
 * - haftalik mashq daqiqalari: ≤ max(+10%, +30 daq);
 * - mashq bo'yicha (nomi bo'yicha): yondashuv/takror/og'irlik ≤ max(+10%, +1 / +2 / +2.5 kg);
 * - ovqat porsiyasi 20% dan ko'p kamaymaydi.
 */
function assertSafeProgression(before: PlanSnapshot, after: PlanSnapshot) {
  const limit = (old: number, step: number) => Math.max(old * 1.1, old + step) + 1e-9;
  const minBefore = weeklyExerciseMin(before), minAfter = weeklyExerciseMin(after);
  if (minAfter > limit(minBefore, 30)) {
    throw err.forbidden(`Haftalik mashq vaqti ${Math.round(minBefore)} → ${Math.round(minAfter)} daqiqa — AI yuklamani bir taklifda ~10% dan ko‘p oshira olmaydi`);
  }
  const oldLoads = exerciseLoads(before);
  for (const [name, now] of exerciseLoads(after)) {
    const prev = oldLoads.get(name);
    if (!prev) continue; // yangi mashq: vaqt budjeti yuqorida cheklangan
    for (const [field, label, step] of [['sets', 'yondashuv', 1], ['reps', 'takror', 2], ['weightKg', 'og‘irlik', 2.5]] as const) {
      const o = prev[field], n = now[field];
      if (n === undefined) continue;
      // Oldin qiymat yo'q edi (masalan og'irliksiz) — AI uni o'zi qo'ya olmaydi.
      if (o === undefined) throw err.forbidden(`${name}: ${label} qo‘shildi — AI yangi yuklama parametrini o‘zi kirita olmaydi`);
      if (n > limit(o, step)) throw err.forbidden(`${name}: ${label} ${o} → ${n} — AI yuklamani bir taklifda ~10% dan ko‘p oshira olmaydi`);
    }
  }
  const oldMeals = mealPortions(before);
  for (const [name, portion] of mealPortions(after)) {
    const prev = oldMeals.get(name);
    if (prev !== undefined && portion < prev * 0.8 - 1e-9) {
      throw err.forbidden(`${name} porsiyasi ${prev} → ${portion} — AI ovqatni keskin kamaytira olmaydi`);
    }
  }
}

export function applyOps(
  snapshot: PlanSnapshot,
  ops: PlanOp[],
  ctx: ApplyContext,
): { snapshot: PlanSnapshot; warnings: Warning[] } {
  const next: PlanSnapshot = structuredClone(snapshot);
  const warnings: Warning[] = [];
  const findAction = (k: string) => next.actions.find((a) => a.stableKey === k);
  const findPhase = (k: string) => next.phases.find((p) => p.stableKey === k);

  for (const op of ops) {
    switch (op.op) {
      case 'add_phase': {
        if (findPhase(op.phase.stableKey)) throw err.invalid(`Bosqich kaliti takrorlandi: ${op.phase.stableKey}`);
        next.phases.push(op.phase);
        break;
      }
      case 'update_phase': {
        const p = findPhase(op.phaseKey);
        if (!p) throw err.notFound(`Bosqich ${op.phaseKey}`);
        Object.assign(p, op.fields);
        break;
      }
      case 'remove_phase': {
        const idx = next.phases.findIndex((p) => p.stableKey === op.phaseKey);
        if (idx < 0) throw err.notFound(`Bosqich ${op.phaseKey}`);
        const orphan = next.actions.filter((a) => a.phaseKey === op.phaseKey).map((a) => a.stableKey);
        if (orphan.length) throw err.invalid('Bosqichda amallar bor; avval ularni ko‘chiring', { orphan });
        next.phases.splice(idx, 1);
        break;
      }
      case 'add_action': {
        if (findAction(op.action.stableKey)) throw err.invalid(`Amal kaliti takrorlandi: ${op.action.stableKey}`);
        if (op.action.phaseKey && !findPhase(op.action.phaseKey)) throw err.notFound(`Bosqich ${op.action.phaseKey}`);
        // `remove_action` + `add_action` bilan ma'naviy cheklovni aylanib o'tib bo'lmaydi.
        if (LLM_AUTHORS.includes(ctx.author) && op.action.domain === 'spiritual') throw err.forbidden(SPIRITUAL_LOCK_MSG);
        // AI yozgan "nega aynan siz uchun" doim taxmin sifatida belgilanadi.
        next.actions.push(LLM_AUTHORS.includes(ctx.author) ? { ...op.action, whyIsAiGuess: true } : op.action);
        break;
      }
      case 'update_action': {
        const a = findAction(op.stableKey);
        if (!a) throw err.notFound(`Amal ${op.stableKey}`);
        if (a.lockedByUser && AI_AUTHORS.includes(ctx.author)) throw err.locked(op.stableKey);
        if (blocksSpiritualLoadChange(ctx.author, a.domain, op.fields)) throw err.forbidden(SPIRITUAL_LOCK_MSG);
        if (op.fields.phaseKey && !findPhase(op.fields.phaseKey)) throw err.notFound(`Bosqich ${op.fields.phaseKey}`);
        const fields = { ...op.fields };
        if (LLM_AUTHORS.includes(ctx.author)) {
          // Soha — foydalanuvchi qarori: aks holda mashqni "other" qilib yuklama chegarasidan chiqarib bo'ladi.
          if (fields.domain !== undefined && fields.domain !== a.domain) throw err.forbidden('AI amal sohasini o‘zgartira olmaydi');
          if (fields.whyForYou !== undefined) fields.whyIsAiGuess = true;
          else delete fields.whyIsAiGuess;
        }
        Object.assign(a, fields);
        break;
      }
      case 'remove_action': {
        const a = findAction(op.stableKey);
        if (!a) throw err.notFound(`Amal ${op.stableKey}`);
        if (a.lockedByUser && AI_AUTHORS.includes(ctx.author)) throw err.locked(op.stableKey);
        next.actions = next.actions.filter((x) => x.stableKey !== op.stableKey);
        break;
      }
      case 'set_schedule': {
        const a = findAction(op.stableKey);
        if (!a) throw err.notFound(`Amal ${op.stableKey}`);
        if (a.lockedByUser && AI_AUTHORS.includes(ctx.author)) throw err.locked(op.stableKey);
        if (blocksSpiritualLoadChange(ctx.author, a.domain, { scheduleRule: op.scheduleRule })) throw err.forbidden(SPIRITUAL_LOCK_MSG);
        a.scheduleRule = op.scheduleRule;
        break;
      }
    }
  }

  if (LLM_AUTHORS.includes(ctx.author)) assertSafeProgression(snapshot, next);
  warnings.push(...detectConflicts(next, ctx.dailyCapacityMin));
  return { snapshot: next, warnings };
}

/** Hafta kunlari bo'yicha vaqt to'qnashuvi va kunlik sig'imdan oshish. Jim tuzatilmaydi — ko'rsatiladi. */
export function detectConflicts(snapshot: PlanSnapshot, dailyCapacityMin?: number): Warning[] {
  const out: Warning[] = [];
  const byWeekday = new Map<number, { key: string; title: string; start: number; end: number }[]>();

  for (const a of snapshot.actions) {
    const r = a.scheduleRule;
    let days: number[] = [];
    if (r.kind === 'daily') days = [1, 2, 3, 4, 5, 6, 7];
    else if (r.kind === 'weekly') days = r.days;
    else if (r.kind === 'once') days = [isoWeekday(r.on)];
    else continue; // interval va date_bound haftalik jadvalga tushmaydi
    const time = 'time' in r ? r.time : undefined;
    if (!time) continue;
    const [h, m] = time.split(':').map(Number);
    const start = h! * 60 + m!;
    const end = start + (a.durationMin ?? 0);
    for (const d of days) {
      const list = byWeekday.get(d) ?? [];
      list.push({ key: a.stableKey, title: a.title, start, end });
      byWeekday.set(d, list);
    }
  }

  for (const [day, list] of byWeekday) {
    const sorted = [...list].sort((x, y) => x.start - y.start);
    for (let i = 1; i < sorted.length; i++) {
      const prev = sorted[i - 1]!, cur = sorted[i]!;
      if (cur.start < prev.end) {
        out.push({
          code: 'time_overlap',
          message: `${dayName(day)}: "${prev.title}" va "${cur.title}" vaqti ustma-ust tushadi`,
          detail: { weekday: day, a: prev.key, b: cur.key },
        });
      }
    }
    if (dailyCapacityMin !== undefined) {
      const total = list.reduce((s, x) => s + (x.end - x.start), 0);
      if (total > dailyCapacityMin) {
        out.push({
          code: 'capacity_exceeded',
          message: `${dayName(day)}: rejalangan ${total} daqiqa, kunlik sig‘im ${dailyCapacityMin} daqiqa`,
          detail: { weekday: day, totalMin: total, capacityMin: dailyCapacityMin },
        });
      }
    }
  }
  return out;
}

const DAYS = ['', 'Dushanba', 'Seshanba', 'Chorshanba', 'Payshanba', 'Juma', 'Shanba', 'Yakshanba'];
export function dayName(d: number): string {
  return DAYS[d] ?? String(d);
}

/** Kuchga kirish sanasi o'tmishga tushmasligi kerak — eski qaydlar o'zgarmaydi. */
export function normalizeEffectiveFrom(effectiveFrom: IsoDate | null | undefined, today: IsoDate): IsoDate {
  if (!effectiveFrom) return today;
  return compareDate(effectiveFrom, today) < 0 ? today : effectiveFrom;
}

export { addDays };
