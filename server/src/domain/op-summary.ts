import type { PlanOp } from './plan-ops.js';
import type { PlanSnapshot } from './types.js';

const DAYS = ['', 'Du', 'Se', 'Chor', 'Pay', 'Ju', 'Sha', 'Ya'];

/** Operatsiyaning bir qatorli, o'qiladigan tavsifi — foydalanuvchi har birini alohida tanlaydi. */
export function describeOp(op: PlanOp, s: PlanSnapshot, all: PlanOp[] = []): string {
  // Shu taklifda qo'shilgan amalga keyingi op lar ham nomi bilan ko'rsatilsin.
  const added = new Map(all.flatMap((o) => (o.op === 'add_action' ? [[o.action.stableKey, o.action.title] as const] : [])));
  const title = (key: string) => s.actions.find((a) => a.stableKey === key)?.title ?? added.get(key) ?? key;
  switch (op.op) {
    case 'add_action': return `Yangi amal: ${op.action.title}`;
    case 'remove_action': return `Olib tashlanadi: ${title(op.stableKey)}`;
    case 'set_schedule': {
      const r = op.scheduleRule;
      const when = r.kind === 'daily' ? 'har kuni' : r.kind === 'weekly' ? r.days.map((d) => DAYS[d]).join(', ') : r.kind;
      return `${title(op.stableKey)}: jadval — ${when}${'time' in r && r.time ? ` ${r.time}` : ''}`;
    }
    case 'update_action': {
      const f = Object.keys(op.fields).map((k) => FIELD[k] ?? k).join(', ');
      return `${title(op.stableKey)}: ${f} o‘zgaradi`;
    }
    case 'add_phase': return `Yangi bosqich: ${op.phase.title}`;
    case 'update_phase': return `Bosqich o‘zgaradi: ${s.phases.find((p) => p.stableKey === op.phaseKey)?.title ?? op.phaseKey}`;
    case 'remove_phase': return `Bosqich olib tashlanadi: ${s.phases.find((p) => p.stableKey === op.phaseKey)?.title ?? op.phaseKey}`;
  }
}

const FIELD: Record<string, string> = {
  durationMin: 'davomiylik', plannedQuantity: 'rejadagi miqdor', scheduleRule: 'jadval', title: 'nomi',
  minimalVariant: 'yengil variant', whyForYou: 'sabab', cue: 'signal', purpose: 'maqsad',
};
