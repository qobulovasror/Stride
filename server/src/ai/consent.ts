import type { Db } from '../db/pool.js';
import type { PlanSnapshot } from '../domain/types.js';

/**
 * AIga ma'lumot yuborish doiralari.
 * `profile`        — profil cheklovlari va faktlari
 * `health_records` — mashq / uyqu / ovqatlanish reja va qaydlari
 * `spiritual`      — ma'naviy amallar va ularning qaydlari
 * `chat_excerpts`  — import qilingan suhbat parchalari
 */
export const CONSENT_SCOPES = ['profile', 'health_records', 'spiritual', 'chat_excerpts'] as const;
export type ConsentScope = (typeof CONSENT_SCOPES)[number];

/**
 * Standart holat — mahsulot rejasi §10 talabi: sog'liq qaydlari, ma'naviy bo'lim va
 * suhbat parchalari AIga faqat foydalanuvchi ochiq ruxsat bergandan keyin yuboriladi.
 *
 * `profile` yoqiq: bular foydalanuvchi o'zi kiritgan yoki import qilgan reja cheklovlari
 * (ish vaqti, jihoz) — sog'liq yoki diniy ma'lumot emas.
 *
 * Ruxsatsiz AI imkoniyati cheklanadi: kontekstda `<yashirilgan>` bloki bo'ladi va
 * ilova AI ekranida nima yuborilmayotganini hamda uni qanday yoqishni ko'rsatadi.
 */
export const DEFAULT_CONSENTS: Record<ConsentScope, boolean> = {
  profile: true,
  health_records: false,
  spiritual: false,
  chat_excerpts: false,
};

/** Mazmun doiralari — AIga yuboriladigan reja/qayd mazmunini ochadi. */
export const CONTENT_SCOPES: ConsentScope[] = ['profile', 'health_records', 'spiritual'];

/**
 * `002` migratsiyasidan oldingi chat xabarlari qaysi doiralar bilan tuzilgani
 * noma'lum. Ular `legacy_unknown` bilan belgilanadi va faqat barcha mazmun
 * doiralari yoqilgan holatda kontekstga kiritiladi.
 */
export const LEGACY_SCOPE = 'legacy_unknown';

/**
 * Hech qanday doira berilmagan holatda yoziladigan belgi.
 * Bo'sh massiv (`'{}'`) YOZILMAYDI: SQL da `'{}' <@ anything` doim rost, shuning uchun
 * bo'sh qiymat "hech narsa yo'q" va "noma'lum (migratsiyagacha)" holatlarini
 * ajratmay qolar edi. Endi bo'sh massiv faqat eski qatorlarda uchraydi va
 * o'qishda ham alohida chiqarib tashlanadi.
 */
export const NO_SCOPE = 'none';

/** Soha → qaysi ruxsat uni ochadi. */
const DOMAIN_SCOPE: Record<string, ConsentScope | null> = {
  exercise: 'health_records',
  sleep: 'health_records',
  nutrition: 'health_records',
  spiritual: 'spiritual',
  screen: null,
  other: null,
};

export type ConsentMap = Record<string, boolean>;

export async function loadConsents(db: Db, userId: string): Promise<ConsentMap> {
  const r = await db.query('select scope, granted from consents where user_id=$1', [userId]);
  const out: ConsentMap = { ...DEFAULT_CONSENTS };
  for (const row of r.rows) out[row.scope] = row.granted === true;
  return out;
}

export function grantedScopes(consents: ConsentMap): ConsentScope[] {
  return CONSENT_SCOPES.filter((s) => consents[s] === true);
}

/** Xabarni yozishda ishlatiladigan doiralar ro'yxati (hech qachon bo'sh emas). */
export function messageScopes(consents: ConsentMap): string[] {
  const granted: string[] = grantedScopes(consents);
  return granted.length ? granted : [NO_SCOPE];
}

/** Chat tarixini filtrlash uchun: berilgan doiralar + (to'liq ruxsatda) legacy. */
export function historyScopes(consents: ConsentMap): string[] {
  const granted: string[] = [...grantedScopes(consents), NO_SCOPE];
  if (CONTENT_SCOPES.every((s) => consents[s] === true)) granted.push(LEGACY_SCOPE);
  return granted;
}

export function domainAllowed(domain: string, consents: ConsentMap): boolean {
  const scope = DOMAIN_SCOPE[domain] ?? null;
  return scope === null || consents[scope] === true;
}

/** Yopiq sohalar ro'yxati — foydalanuvchiga ham, promptdagi izohga ham. */
export function withheldDomains(consents: ConsentMap): string[] {
  const out: string[] = [];
  if (!consents.health_records) out.push('mashq, uyqu va ovqatlanish qaydlari');
  if (!consents.spiritual) out.push('ma’naviy amallar');
  if (!consents.profile) out.push('profil faktlari');
  return out;
}

export function scopeLabel(scope: string): string {
  switch (scope) {
    case 'profile': return 'Profil cheklovlari';
    case 'health_records': return 'Sog‘liq qaydlari';
    case 'spiritual': return 'Ma’naviy bo‘lim';
    case 'chat_excerpts': return 'Suhbat parchalari';
    default: return scope;
  }
}

/**
 * Ruxsat berilmagan sohalardagi amallar va faqat shunday amallardan iborat bosqichlar
 * chiqariladi. Ichki AI konteksti va MCP bir xil qoida bilan filtrlaydi.
 */
export function filterSnapshot(full: PlanSnapshot, consents: ConsentMap) {
  const actions = full.actions.filter((a) => domainAllowed(a.domain, consents));
  const phaseHasAllowed = new Set(actions.map((a) => a.phaseKey).filter(Boolean) as string[]);
  const phaseHadAny = new Set(full.actions.map((a) => a.phaseKey).filter(Boolean) as string[]);
  const phases = full.phases.filter((ph) => !phaseHadAny.has(ph.stableKey) || phaseHasAllowed.has(ph.stableKey));
  return {
    snapshot: { ...full, phases, actions },
    hiddenActions: full.actions.length - actions.length,
    hiddenPhases: full.phases.length - phases.length,
  };
}
