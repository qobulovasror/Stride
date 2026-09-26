import type { Db } from '../db/pool.js';
import { loadSnapshot } from '../db/plan-repo.js';
import { loadOccurrenceRecords } from '../db/stats-repo.js';
import { summarize, weeklySeries, type OccurrenceRecord } from '../domain/stats.js';
import { addDays, todayIn, type IsoDate } from '../domain/dates.js';
import type { PlanSnapshot } from '../domain/types.js';
import { neutralizeTags as n } from './prompts.js';
import {
  CONSENT_SCOPES, domainAllowed, filterSnapshot, grantedScopes, loadConsents, withheldDomains,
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
  /** Oxirgi qaydlardan sifat signallari: qiyinlik, o'tkazish sababi, izohlar (ruxsat doirasida). */
  feedback: Array<{ stableKey: string; avgDifficulty: number | null; skipReasons: Record<string, number>; notes: string[] }>;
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
  let feedback: AiContext['feedback'] = [];
  let stats: ReturnType<typeof summarize> | null = null;
  let series: ReturnType<typeof weeklySeries> = [];

  if (plan?.current_version_id) {
    const full = await loadSnapshot(db, plan.id, plan.current_version_id);
    // Bosqich nomlari ham mazmun oshkor qiladi: agar bosqichdagi BARCHA amallar
    // yashirilgan bo'lsa, bosqichning o'zi ham promptga kirmaydi.
    const filtered = filterSnapshot(full, consents);
    snapshot = filtered.snapshot;
    if (filtered.hiddenActions > 0) withheld.push(`${filtered.hiddenActions} ta yopiq sohadagi amal`);
    if (filtered.hiddenPhases > 0) withheld.push(`${filtered.hiddenPhases} ta bosqich`);
    const allowedKeys = new Set(snapshot.actions.map((a) => a.stableKey));
    allowedActionKeys = allowedKeys;

    const from = options.from ?? addDays(today, -13);
    const to = options.to ?? today;
    const all = await loadOccurrenceRecords(db, userId, from, to, plan.id);
    const records: OccurrenceRecord[] = all.filter((r) => domainAllowed(r.domain, consents));
    stats = summarize(records, from, to, today);
    series = weeklySeries(records, from, to, today);
    feedback = await loadFeedback(db, userId, plan.id, from, to, consents);
  }

  return {
    planId: plan?.id ?? null,
    snapshot,
    stats,
    series,
    today,
    feedback,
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

/** Import qilingan fakt foydalanuvchi tasdiqlagan fakt bilan teng ishonchli emas. */
const FACT_LABEL: Record<string, string> = {
  user_confirmed: 'tasdiqlangan', imported: 'importdan', ai_inferred: 'AI taxmini',
};

export function renderContext(ctx: AiContext): string {
  const lines: string[] = [`<bugun>${ctx.today}</bugun>`];
  if (ctx.facts.length) {
    lines.push('<profil>');
    for (const f of ctx.facts) {
      lines.push(`- [${FACT_LABEL[f.confidence] ?? 'AI taxmini'}] ${n(f.label)}: ${n(f.value)}${f.validTo ? ` (amal qiladi: ${f.validTo} gacha)` : ''}`);
    }
    lines.push('</profil>');
  }
  if (ctx.snapshot) {
    lines.push(`<reja versiya="${ctx.snapshot.versionNo}" id="${ctx.snapshot.versionId}">`);
    for (const ph of ctx.snapshot.phases) {
      lines.push(`  bosqich ${ph.stableKey} (${ph.horizon}, ${ph.status}): ${n(ph.title)}${ph.startsOn ? ` ${ph.startsOn}..${ph.endsOn ?? ''}` : ''}`);
    }
    for (const a of ctx.snapshot.actions) {
      lines.push(`  amal ${a.stableKey} [${a.domain}]${a.lockedByUser ? ' [QULFLANGAN]' : ''}: ${n(a.title)} · ${JSON.stringify(a.scheduleRule)} · ${a.durationMin ?? '?'} daq · reja: ${n(JSON.stringify(a.plannedQuantity ?? {}))}`);
    }
    lines.push('</reja>');
  }
  if (ctx.stats) {
    lines.push(`<statistika davr="${ctx.stats.from}..${ctx.stats.to}" manba="ilova hisobi">`);
    lines.push(`  ${JSON.stringify(ctx.stats.counts)} · jami ${ctx.stats.total} · qayd qamrovi ${ctx.stats.coveragePct ?? 'yo‘q'}%`);
    for (const a of ctx.stats.byAction) lines.push(`  ${a.stableKey}: ${JSON.stringify(a.counts)}`);
    lines.push('</statistika>');
  }
  if (ctx.feedback.length) {
    // Amershi G13: foydalanuvchi xulqidan o'rganish — faqat sanalar, sabablar va qisqa izohlar.
    lines.push('<qaydlar manba="foydalanuvchi izohlari">');
    for (const f of ctx.feedback) {
      const parts = [
        f.avgDifficulty !== null ? `o‘rtacha qiyinlik ${f.avgDifficulty}/5` : null,
        Object.keys(f.skipReasons).length ? `o‘tkazish sabablari ${JSON.stringify(f.skipReasons)}` : null,
        f.notes.length ? `izohlar: ${f.notes.map((x) => `"${n(x)}"`).join('; ')}` : null,
      ].filter(Boolean);
      lines.push(`  ${f.stableKey}: ${parts.join(' · ')}`);
    }
    lines.push('</qaydlar>');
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


/** Mobil `SessionScreen.skipReasons` bilan bir xil. */
const SKIP_REASONS = new Set(['time', 'fatigue', 'pain', 'motivation', 'environment', 'forgot']);

/** Qiyinlik (1 oson … 5 juda qiyin), o'tkazish sababi va oxirgi 3 izoh — ruxsat berilgan sohalar bo'yicha. */
async function loadFeedback(db: Db, userId: string, planId: string, from: IsoDate, to: IsoDate, consents: ConsentMap) {
  const r = await db.query(
    `select o.action_stable_key as key, a.domain, e.difficulty, e.note,
            e.actual_payload->>'skipReason' as skip_reason, e.recorded_at
       from completion_events e
       join scheduled_occurrences o on o.id = e.occurrence_id
       -- Inner join: sohasi noma'lum qayd ruxsat tekshiruvidan "boshqa" deb o'tib ketmasin.
       join action_definitions a on a.plan_version_id = o.plan_version_id and a.stable_key = o.action_stable_key
      where e.user_id = $1 and o.plan_id = $2 and e.superseded_by is null and o.archived_at is null
        and o.scheduled_date between $3 and $4
      order by e.recorded_at desc limit 300`,
    [userId, planId, from, to],
  );
  const by = new Map<string, { d: number[]; skip: Map<string, number>; notes: string[] }>();
  for (const row of r.rows) {
    if (!domainAllowed(row.domain, consents)) continue;
    const x = by.get(row.key) ?? { d: [], skip: new Map<string, number>(), notes: [] };
    if (row.difficulty) x.d.push(row.difficulty);
    // Sabab mijozdan erkin matn bo'lib keladi: faqat ma'lum ro'yxat promptga kiradi (injection yo'q).
    if (SKIP_REASONS.has(row.skip_reason)) x.skip.set(row.skip_reason, (x.skip.get(row.skip_reason) ?? 0) + 1);
    if (row.note && x.notes.length < 3) x.notes.push(Array.from(String(row.note)).slice(0, 200).join(''));
    by.set(row.key, x);
  }
  return [...by].map(([stableKey, x]) => ({
    stableKey,
    avgDifficulty: x.d.length ? Math.round((x.d.reduce((a, b) => a + b, 0) / x.d.length) * 10) / 10 : null,
    skipReasons: Object.fromEntries(x.skip), notes: x.notes,
  })).filter((f) => f.avgDifficulty !== null || f.notes.length || Object.keys(f.skipReasons).length);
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
