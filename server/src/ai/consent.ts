import type { Db } from '../db/pool.js';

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
 * Standart holat. Sabab:
 * - `profile` va `health_records` yoqiq: ilovaning asosiy AI vazifalari (tushuntirish,
 *   vaqtga moslash, haftalik sharh) shu ma'lumotsiz umuman ishlamaydi; foydalanuvchi
 *   ularni bir teginishda o'chira oladi va nima yuborilayotgani AI ekranida ko'rinadi.
 * - `spiritual` o'chiq: diniy amal ma'lumoti alohida sezgir; foydalanuvchi ataylab yoqadi.
 * - `chat_excerpts` o'chiq: import qilingan suhbat matni o'z-o'zidan AIga qaytarilmaydi.
 */
export const DEFAULT_CONSENTS: Record<ConsentScope, boolean> = {
  profile: true,
  health_records: true,
  spiritual: false,
  chat_excerpts: false,
};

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
