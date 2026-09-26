import { pool, type Db } from '../db/pool.js';
import { aiProvider } from './index.js';
import { AiUnavailableError } from './provider.js';
import { CHAT_SYSTEM, REVIEW_SYSTEM } from './prompts.js';
import { chatJsonSchema, chatProposalOut, weeklyReviewJsonSchema, weeklyReviewOut } from './schemas.js';
import { buildAiContext, renderContext } from './context.js';
import { historyScopes, messageScopes } from './consent.js';
import { planOps } from '../domain/plan-ops.js';
import { createProposal, dailyCapacity } from '../domain/proposal-service.js';
import { summarize, weeklySeries } from '../domain/stats.js';
import { loadOccurrenceRecords } from '../db/stats-repo.js';
import { addDays, weekStart, todayIn, type IsoDate } from '../domain/dates.js';
import { config } from '../lib/config.js';
import { recordAiTokens, reserveAiRequest } from './quota.js';
import { DomainError, err } from '../domain/errors.js';
import { detectSafety } from '../domain/safety.js';

export async function chat(ctx: { userId: string; timezone: string }, message: string, planId?: string) {
  const provider = aiProvider();
  const aiCtx = await buildAiContext(pool, ctx.userId, ctx.timezone, planId ? { planId } : {});
  // Ruxsat bekor qilingan bo'lsa, o'sha doiraga tayangan eski xabarlar qaytarilmaydi.
  const history = await pool.query(
    // `cardinality(...) > 0` — migratsiya qo'llanmagan bazalarda ham eski
    // (bo'sh scope li) xabarlar kontekstga tushmasligi uchun ikkinchi himoya.
    `select role, content from chat_messages
      where user_id=$1 and cardinality(context_scopes) > 0 and context_scopes <@ $2::text[]
      order by created_at desc limit 8`,
    [ctx.userId, historyScopes(aiCtx.consents)],
  );
  await pool.query(
    'insert into chat_messages (user_id, role, content, context_scopes) values ($1,$2,$3,$4)',
    [ctx.userId, 'user', message, messageScopes(aiCtx.consents)],
  );

  // Shoshilinch belgi: modelga yuborilmaydi va AI kvotasi sarflanmaydi — faqat aniq yo'naltirish.
  /** Javob saqlanadi va uning ID si qaytadi — foydalanuvchi keyin baho bera oladi (Amershi G15). */
  const saveReply = async (content: string, meta: unknown, proposalId: string | null = null) =>
    (await pool.query(
      `insert into chat_messages (user_id, role, content, proposal_id, meta, context_scopes)
       values ($1,'assistant',$2,$3,$4,$5) returning id`,
      [ctx.userId, content, proposalId, JSON.stringify(meta), messageScopes(aiCtx.consents)],
    )).rows[0].id as string;

  const safety = detectSafety(message);
  if (safety?.flag === 'urgent') {
    const messageId = await saveReply(safety.message, { safety: safety.flag });
    return { messageId, reply: safety.message, proposal: null, safety, provider: 'safety', model: 'rules', withheldFromAi: aiCtx.withheld };
  }

  const messages = [
    ...history.rows.reverse().filter((m) => m.role !== 'system').map((m) => ({ role: m.role as 'user' | 'assistant', content: m.content })),
    { role: 'user' as const, content: `${renderContext(aiCtx)}\n\n<savol>\n${message}\n</savol>` },
  ];

  // Kvota tashqi chaqiruvdan OLDIN band qilinadi.
  const reservation = await reserveAiRequest(ctx.userId, 'chat');
  let res;
  try {
    res = await provider.complete({ system: CHAT_SYSTEM, messages, jsonSchema: chatJsonSchema as never, maxTokens: config.ai.maxOutputTokens });
  } catch (e) {
    // Provayderga chiqib bo'lmadi — kvota qaytariladi.
    // Foydalanuvchi matni saqlanib qoladi, qo'lda davom etish mumkin.
    await reservation.release();
    throw new AiUnavailableError((e as Error).message);
  }
  await recordAiTokens(pool, ctx.userId, 'chat', res.usage);

  const parsed = chatProposalOut.safeParse(res.json ?? { reply: res.text ?? '' });
  if (!parsed.success) {
    throw err.invalid('AI javobi sxemaga mos kelmadi', { issues: parsed.error.issues.slice(0, 5) });
  }
  const out = parsed.data;
  // Xavfli signal bo'lsa AI taklifi rejaga umuman tushmaydi (model qoidani buzgan bo'lsa ham).
  if (safety && out.proposal) {
    const messageId = await saveReply(out.reply, { proposalRejected: 'safety', flag: safety.flag });
    return {
      messageId, reply: out.reply, proposal: null, safety, provider: res.provider, model: res.model,
      proposalError: 'Xavfsizlik sababli reja o‘zgarishi taklif qilinmadi.', withheldFromAi: aiCtx.withheld,
    };
  }

  let proposal: { id: string; status: string; warnings: unknown[]; diff: unknown } | null = null;
  if (out.proposal && out.proposal.ops.length > 0 && aiCtx.planId && aiCtx.snapshot) {
    const ops = planOps.safeParse(out.proposal.ops);
    if (!ops.success) {
      // Domen qoidasiga mos kelmagan taklif rejaga yozilmaydi.
      const messageId = await saveReply(out.reply, { proposalRejected: 'schema', issues: ops.error.issues.slice(0, 5) });
      return { messageId, reply: out.reply, proposal: null, proposalError: 'AI taklifi tekshiruvdan o‘tmadi va qo‘llanmadi.', provider: res.provider, model: res.model };
    }
    const capacity = await dailyCapacity(pool, ctx.userId);
    let created;
    try {
      created = await createProposal(pool, { userId: ctx.userId, timezone: ctx.timezone, origin: 'ai_chat', dailyCapacityMin: capacity }, {
      planId: aiCtx.planId, baseVersionId: aiCtx.snapshot.versionId,
      title: out.proposal.title, summary: out.proposal.summary,
      rationale: out.proposal.rationale ?? undefined, assumptions: out.proposal.assumptions,
      evidenceClaimIds: [], sourceIds: [], scope: out.proposal.scope,
      effectiveFrom: out.proposal.effectiveFrom ?? undefined,
      ops: ops.data, unverifiedClaims: out.proposal.unverifiedClaims,
      });
    } catch (e) {
      // Domen qoidasi (yuklama chegarasi, qulf, ma'naviy soha) taklifni rad etdi: javob yo'qolmaydi,
      // sababi foydalanuvchiga aniq ko'rsatiladi (Amershi G2, G11).
      if (!(e instanceof DomainError)) throw e;
      const proposalError = `AI taklifi qoidaga mos kelmadi va qo‘llanmadi: ${e.message}`;
      // Sabab tarixda ham qoladi (qayta ochilganda yo'qolmaydi).
      const messageId = await saveReply(`${out.reply}\n\n⚠ ${proposalError}`, { proposalRejected: 'domain', reason: e.message });
      return {
        messageId, reply: out.reply, proposal: null, safety, provider: res.provider, model: res.model,
        proposalError, withheldFromAi: aiCtx.withheld,
      };
    }
    proposal = { id: created.id, status: created.status, warnings: created.warnings, diff: created.diff };
  }

  const messageId = await saveReply(out.reply, { provider: res.provider, model: res.model }, proposal?.id ?? null);

  return {
    messageId, reply: out.reply, proposal, safety, provider: res.provider, model: res.model,
    // Ruxsat berilmagani uchun nimalar yuborilmagani foydalanuvchiga ochiq ko'rsatiladi.
    withheldFromAi: aiCtx.withheld,
  };
}

export async function weeklyReview(ctx: { userId: string; timezone: string }, planId: string, periodFrom?: IsoDate) {
  const today = todayIn(ctx.timezone);
  const from = periodFrom ?? addDays(weekStart(today), -7);
  const to = addDays(from, 6);

  // Foydalanuvchiga TO'LIQ statistika qaytadi.
  const records = await loadOccurrenceRecords(pool, ctx.userId, from, to, planId);
  const stats = summarize(records, from, to, today);
  const series = weeklySeries(records, from, to, today);

  // AIga esa faqat ruxsat berilgan sohalar subseti yuboriladi.
  const aiCtx = await buildAiContext(pool, ctx.userId, ctx.timezone, { planId, from, to });

  let narrative: string | null = null;
  let provider: string | null = null, model: string | null = null;
  let reservation: Awaited<ReturnType<typeof reserveAiRequest>> | null = null;
  try {
    const p = aiProvider();
    reservation = await reserveAiRequest(ctx.userId, 'review');
    const res = await p.complete({
      system: REVIEW_SYSTEM,
      messages: [{
        role: 'user',
        content: `${renderContext(aiCtx)}\n<statistika>\n${JSON.stringify({ stats: aiCtx.stats, series: aiCtx.series }, null, 1)}\n</statistika>`,
      }],
      jsonSchema: weeklyReviewJsonSchema as never,
      maxTokens: 1024,
    });
    await recordAiTokens(pool, ctx.userId, 'review', res.usage);
    const parsed = weeklyReviewOut.safeParse(res.json ?? { narrative: res.text });
    if (parsed.success) {
      narrative = parsed.data.observation ? `${parsed.data.narrative}\n\n${parsed.data.observation}` : parsed.data.narrative;
      provider = res.provider; model = res.model;
    }
  } catch {
    // AI ishlamasa (yoki kvota tugagan bo'lsa) ham statistika ko'rsatiladi.
    await reservation?.release();
    narrative = null;
  }

  const saved = await pool.query(
    `insert into weekly_reviews (user_id, plan_id, period_from, period_to, stats, narrative, ai_provider, ai_model)
     values ($1,$2,$3,$4,$5,$6,$7,$8)
     on conflict (user_id, plan_id, period_from) do update
       set stats=excluded.stats, narrative=excluded.narrative, ai_provider=excluded.ai_provider, ai_model=excluded.ai_model
     returning id`,
    [ctx.userId, planId, from, to, JSON.stringify({ stats, series }), narrative, provider, model],
  );
  return {
    id: saved.rows[0].id as string, from, to, stats, series, narrative,
    aiAvailable: narrative !== null, provider, model,
    // Qaysi qismlar AIga yuborilmagani foydalanuvchiga ochiq ko'rsatiladi.
    withheldFromAi: aiCtx.withheld,
  };
}
