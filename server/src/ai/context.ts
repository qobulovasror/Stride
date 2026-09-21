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

  const facts = await db.query(
    `select category, label, value, confidence, valid_from, valid_to from profile_facts
      where user_id=$1 and share_with_ai = true
        and (valid_from is null or valid_from <= $2::date)
        and (valid_to is null or valid_to >= $2::date)
      order by updated_at desc limit 60`, [userId, today],
  );

  const declined = await db.query('select pattern_key from proposal_preferences where user_id=$1', [userId]);

  let snapshot: PlanSnapshot | null = null;
  let stats: ReturnType<typeof summarize> | null = null;
  if (plan?.current_version_id) {
    snapshot = await loadSnapshot(db, plan.id, plan.current_version_id);
    const from = addDays(today, -13);
    const records = await loadOccurrenceRecords(db, userId, from, today, plan.id);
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
    lines.push('<statistika davr="oxirgi 14 kun" manba="ilova hisobi">');
    lines.push(`  ${JSON.stringify(ctx.stats.counts)} · jami ${ctx.stats.total} · qayd qamrovi ${ctx.stats.coveragePct ?? 'yo‘q'}%`);
    for (const a of ctx.stats.byAction) lines.push(`  ${a.stableKey}: ${JSON.stringify(a.counts)}`);
    lines.push('</statistika>');
  }
  if (ctx.declinedPatterns.length) {
    lines.push(`<rad_etilgan>${ctx.declinedPatterns.join(', ')}</rad_etilgan>`);
  }
  return lines.join('\n');
}
