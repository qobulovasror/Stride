import type { Db } from '../db/pool.js';
import { loadSnapshot } from '../db/plan-repo.js';
import { loadOccurrenceRecords } from '../db/stats-repo.js';
import { summarize } from '../domain/stats.js';
import { addDays, todayIn, type IsoDate } from '../domain/dates.js';
import type { PlanSnapshot } from '../domain/types.js';

export interface AiContext {
  planId: string | null;
  snapshot: PlanSnapshot | null;
  facts: Array<{ label: string; value: string; confidence: string; category: string; validFrom: string | null; validTo: string | null }>;
  stats: ReturnType<typeof summarize> | null;
  today: IsoDate;
  declinedPatterns: string[];
  /** Ruxsat berilmagani uchun kontekstdan chiqarilgan qismlar. */
  withheld: string[];
}

/**
 * Ulashish doiralari. Standart holat: faqat `profile` yoqilgan.
 * Sog'liq qaydlari, ma'naviy bo'lim va suhbat parchalari foydalanuvchi
 * ochiq ruxsat bermaguncha AI kontekstiga qo'shilmaydi.
 */
export const CONSENT_SCOPES = ['profile', 'health_records', 'spiritual', 'chat_excerpts'] as const;

async function loadConsents(db: Db, userId: string): Promise<Record<string, boolean>> {
  const r = await db.query('select scope, granted from consents where user_id=$1', [userId]);
  const out: Record<string, boolean> = {};
  for (const row of r.rows) out[row.scope] = row.granted === true;
  return out;
}

/**
 * AIga faqat ruxsat berilgan ma'lumot yuboriladi.
 * Statistika shu yerda DETERMINISTIK hisoblanadi; AI raqamni qayta hisoblamaydi.
 */
export async function buildAiContext(db: Db, userId: string, timezone: string, planId?: string): Promise<AiContext> {
  const today = todayIn(timezone);
  const p = planId
    ? await db.query('select id, current_version_id from plans where id=$1 and user_id=$2', [planId, userId])
    : await db.query('select id, current_version_id from plans where user_id=$1 order by updated_at desc limit 1', [userId]);
  const plan = p.rows[0];

  const consents = await loadConsents(db, userId);
  const withheld: string[] = [];

  // `profile` ruxsati bo'lmasa profil faktlari umuman yuborilmaydi.
  const facts = consents.profile
    ? await db.query(
        `select category, label, value, confidence, valid_from, valid_to from profile_facts
          where user_id=$1 and share_with_ai = true
            and ($3::boolean or category <> 'health')
            and (valid_from is null or valid_from <= $2::date)
            and (valid_to is null or valid_to >= $2::date)
          order by updated_at desc limit 60`, [userId, today, consents.health_records === true],
      )
    : { rows: [] as Array<Record<string, unknown>> };
  if (!consents.profile) withheld.push('profil faktlari');
  else if (!consents.health_records) withheld.push('sog\u2018liq toifasidagi faktlar');

  const declined = await db.query('select pattern_key from proposal_preferences where user_id=$1', [userId]);

  let snapshot: PlanSnapshot | null = null;
  let stats: ReturnType<typeof summarize> | null = null;
  if (plan?.current_version_id) {
    snapshot = await loadSnapshot(db, plan.id, plan.current_version_id);
    // Ma'naviy bo'lim ruxsatsiz AIga ko'rsatilmaydi.
    if (!consents.spiritual) {
      const hidden = snapshot.actions.filter((a) => a.domain === 'spiritual').length;
      if (hidden > 0) {
        snapshot = { ...snapshot, actions: snapshot.actions.filter((a) => a.domain !== 'spiritual') };
        withheld.push(`${hidden} ta ma\u2019naviy amal`);
      }
    }
    const from = addDays(today, -13);
    const allRecords = await loadOccurrenceRecords(db, userId, from, today, plan.id);
    const records = consents.spiritual ? allRecords : allRecords.filter((r) => r.domain !== 'spiritual');
    stats = summarize(records, from, today, today);
  }

  return {
    planId: plan?.id ?? null,
    snapshot,
    stats,
    today,
    facts: facts.rows.map((f) => ({
      category: f.category, label: f.label, value: f.value, confidence: f.confidence,
      validFrom: f.valid_from ? String(f.valid_from) : null, validTo: f.valid_to ? String(f.valid_to) : null,
    })),
    declinedPatterns: declined.rows.map((d) => d.pattern_key),
    withheld,
  };
}

export function chatExcerptsAllowed(consents: Record<string, boolean>): boolean {
  return consents.chat_excerpts === true;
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
    lines.push('<statistika davr="oxirgi 14 kun" manba="ilova hisobi">');
    lines.push(`  ${JSON.stringify(ctx.stats.counts)} · jami ${ctx.stats.total} · qayd qamrovi ${ctx.stats.coveragePct ?? 'yo‘q'}%`);
    for (const a of ctx.stats.byAction) lines.push(`  ${a.stableKey}: ${JSON.stringify(a.counts)}`);
    lines.push('</statistika>');
  }
  if (ctx.declinedPatterns.length) {
    lines.push(`<rad_etilgan>${ctx.declinedPatterns.join(', ')}</rad_etilgan>`);
  }
  if (ctx.withheld.length) {
    // AI yashirilgan qismlar borligini biladi, lekin mazmunini ko'rmaydi.
    lines.push(`<yashirilgan>Foydalanuvchi ruxsat bermagani uchun berilmadi: ${ctx.withheld.join(', ')}. Ular haqida taxmin qilma.</yashirilgan>`);
  }
  return lines.join('\n');
}
