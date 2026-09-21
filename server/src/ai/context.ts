import type { Db } from '../db/pool.js';
import { loadSnapshot } from '../db/plan-repo.js';
import { loadOccurrenceRecords } from '../db/stats-repo.js';
import { summarize, weeklySeries, type OccurrenceRecord } from '../domain/stats.js';
import { addDays, todayIn, type IsoDate } from '../domain/dates.js';
import type { PlanSnapshot } from '../domain/types.js';
import {
  CONSENT_SCOPES, domainAllowed, grantedScopes, loadConsents, withheldDomains,
  type ConsentMap, type ConsentScope,
} from './consent.js';

export { CONSENT_SCOPES, loadConsents, grantedScopes };
export type { ConsentScope, ConsentMap };

export interface AiContext {
  planId: string | null;
  /** AIga yuborish uchun FILTRLANGAN snapshot. Foydalanuvchi ekrani uchun emas. */
  snapshot: PlanSnapshot | null;
  facts: Array<{ label: string; value: string; confidence: string; category: string; validFrom: string | null; validTo: string | null }>;
  stats: ReturnType<typeof summarize> | null;
  series: ReturnType<typeof weeklySeries>;
  today: IsoDate;
  declinedPatterns: string[];
  /** Ruxsat berilmagani uchun kontekstdan chiqarilgan qismlar. */
  withheld: string[];
  consents: ConsentMap;
  granted: ConsentScope[];
}

export interface BuildContextOptions {
  planId?: string;
  /** Statistika davri; berilmasa oxirgi 14 kun. */
  from?: IsoDate;
  to?: IsoDate;
}

/**
 * AIga beriladigan yagona kontekst quruvchi. Chat, haftalik sharh va boshqa
 * chaqiruvlar shu funksiyadan o'tadi — ruxsatlar bitta joyda qo'llanadi.
 * Statistika DETERMINISTIK hisoblanadi; AI raqamni qayta hisoblamaydi.
 */
export async function buildAiContext(
  db: Db, userId: string, timezone: string, options: BuildContextOptions = {},
): Promise<AiContext> {
  const today = todayIn(timezone);
  const consents = await loadConsents(db, userId);
  const withheld = withheldDomains(consents);

  const p = options.planId
    ? await db.query('select id, current_version_id from plans where id=$1 and user_id=$2', [options.planId, userId])
    : await db.query('select id, current_version_id from plans where user_id=$1 order by updated_at desc limit 1', [userId]);
  const plan = p.rows[0];

  // `profile` o'chiq bo'lsa faktlar umuman yuborilmaydi;
  // `health_records` o'chiq bo'lsa `health` toifasi ham chiqariladi.
  const facts = consents.profile
    ? await db.query(
        `select category, label, value, confidence, valid_from, valid_to from profile_facts
          where user_id=$1 and share_with_ai = true
            and ($3::boolean or category <> 'health')
            and (valid_from is null or valid_from <= $2::date)
            and (valid_to is null or valid_to >= $2::date)
          order by updated_at desc limit 60`,
        [userId, today, consents.health_records === true],
      )
    : { rows: [] as Array<Record<string, unknown>> };

  const declined = await db.query('select pattern_key from proposal_preferences where user_id=$1', [userId]);
  // Rad etish qoidalari amal kalitini o'z ichiga oladi — yashirilgan amalnikini bermaymiz.
  let allowedActionKeys: Set<string> | null = null;

  let snapshot: PlanSnapshot | null = null;
  let stats: ReturnType<typeof summarize> | null = null;
  let series: ReturnType<typeof weeklySeries> = [];

  if (plan?.current_version_id) {
    const full = await loadSnapshot(db, plan.id, plan.current_version_id);
    const allowed = full.actions.filter((a) => domainAllowed(a.domain, consents));
    const hidden = full.actions.length - allowed.length;

    // Bosqich nomlari ham mazmun oshkor qiladi: agar bosqichdagi BARCHA amallar
    // yashirilgan bo'lsa, bosqichning o'zi ham promptga kirmaydi.
    const allowedKeys = new Set(allowed.map((a) => a.stableKey));
    const phaseHasAllowed = new Set(allowed.map((a) => a.phaseKey).filter(Boolean) as string[]);
    const phaseHadAny = new Set(full.actions.map((a) => a.phaseKey).filter(Boolean) as string[]);
    const visiblePhases = full.phases.filter(
      (ph) => !phaseHadAny.has(ph.stableKey) || phaseHasAllowed.has(ph.stableKey),
    );
    const hiddenPhases = full.phases.length - visiblePhases.length;

    snapshot = { ...full, phases: visiblePhases, actions: allowed };
    if (hidden > 0) withheld.push(`${hidden} ta yopiq sohadagi amal`);
    if (hiddenPhases > 0) withheld.push(`${hiddenPhases} ta bosqich`);
    allowedActionKeys = allowedKeys;

    const from = options.from ?? addDays(today, -13);
    const to = options.to ?? today;
    const all = await loadOccurrenceRecords(db, userId, from, to, plan.id);
    const records: OccurrenceRecord[] = all.filter((r) => domainAllowed(r.domain, consents));
    stats = summarize(records, from, to, today);
    series = weeklySeries(records, from, to, today);
  }

  return {
    planId: plan?.id ?? null,
    snapshot,
    stats,
    series,
    today,
    facts: facts.rows.map((f) => ({
      category: f.category as string, label: f.label as string, value: f.value as string,
      confidence: f.confidence as string,
      validFrom: f.valid_from ? String(f.valid_from) : null,
      validTo: f.valid_to ? String(f.valid_to) : null,
    })),
    declinedPatterns: declined.rows
      .map((d) => d.pattern_key as string)
      .filter((key) => patternIsVisible(key, allowedActionKeys)),
    withheld,
    consents,
    granted: grantedScopes(consents),
  };
}

export function renderContext(ctx: AiContext): string {
  const lines: string[] = [`<bugun>${ctx.today}</bugun>`];
  if (ctx.facts.length) {
    lines.push('<profil>');
    for (const f of ctx.facts) {
      lines.push(`- [${f.confidence === 'user_confirmed' ? 'tasdiqlangan' : 'AI taxmini'}] ${f.label}: ${f.value}${f.validTo ? ` (amal qiladi: ${f.validTo} gacha)` : ''}`);
    }
    lines.push('</profil>');
  }
  if (ctx.snapshot) {
    lines.push(`<reja versiya="${ctx.snapshot.versionNo}" id="${ctx.snapshot.versionId}">`);
    for (const ph of ctx.snapshot.phases) {
      lines.push(`  bosqich ${ph.stableKey} (${ph.horizon}, ${ph.status}): ${ph.title}${ph.startsOn ? ` ${ph.startsOn}..${ph.endsOn ?? ''}` : ''}`);
    }
    for (const a of ctx.snapshot.actions) {
      lines.push(`  amal ${a.stableKey} [${a.domain}]${a.lockedByUser ? ' [QULFLANGAN]' : ''}: ${a.title} · ${JSON.stringify(a.scheduleRule)} · ${a.durationMin ?? '?'} daq · reja: ${JSON.stringify(a.plannedQuantity ?? {})}`);
    }
    lines.push('</reja>');
  }
  if (ctx.stats) {
    lines.push(`<statistika davr="${ctx.stats.from}..${ctx.stats.to}" manba="ilova hisobi">`);
    lines.push(`  ${JSON.stringify(ctx.stats.counts)} · jami ${ctx.stats.total} · qayd qamrovi ${ctx.stats.coveragePct ?? 'yo‘q'}%`);
    for (const a of ctx.stats.byAction) lines.push(`  ${a.stableKey}: ${JSON.stringify(a.counts)}`);
    lines.push('</statistika>');
  }
  if (ctx.declinedPatterns.length) {
    lines.push(`<rad_etilgan>${ctx.declinedPatterns.join(', ')}</rad_etilgan>`);
  }
  if (ctx.withheld.length) {
    // AI yashirilgan qismlar borligini biladi, lekin mazmunini ko'rmaydi.
    lines.push(`<yashirilgan>Foydalanuvchi ruxsat bermagani uchun berilmadi: ${ctx.withheld.join(', ')}. Ular haqida taxmin qilma va so'rama.</yashirilgan>`);
  }
  return lines.join('\n');
}


/**
 * `pattern_key` ko'rinishlari: `update_action:<stableKey>`, `remove_action:<stableKey>`,
 * `add:<domain>:<stableKey>`. Oxirgi segment amal kaliti bo'ladi.
 * Reja yuklanmagan bo'lsa (kalitlar ro'yxati yo'q) hech narsa yuborilmaydi.
 */
function patternIsVisible(key: string, allowed: Set<string> | null): boolean {
  if (!allowed) return false;
  const parts = key.split(':');
  const stableKey = parts.at(-1) ?? '';
  return allowed.has(stableKey);
}
