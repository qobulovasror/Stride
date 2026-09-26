import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { chat, weeklyReview } from '../ai/chat-service.js';
import { aiStatus } from '../ai/index.js';
import { buildAiContext } from '../ai/context.js';
import { isoDate } from '../domain/types.js';
import { err } from '../domain/errors.js';

export async function aiRoutes(app: FastifyInstance) {
  app.addHook('preHandler', authHook);

  app.get('/v1/ai/status', async () => aiStatus());

  app.post('/v1/ai/chat', async (req) => {
    const p = principal(req);
    const body = z.object({ message: z.string().min(1).max(4000), planId: z.uuid().optional() }).parse(req.body);
    return chat({ userId: p.userId, timezone: p.timezone }, body.message, body.planId);
  });

  app.post('/v1/ai/messages/:id/feedback', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({ helpful: z.boolean().nullable() }).parse(req.body);
    const r = await pool.query(
      `update chat_messages set feedback=$3, feedback_at=now()
        where id=$1 and user_id=$2 and role='assistant' returning id`,
      [id, p.userId, body.helpful === null ? null : body.helpful ? 1 : -1],
    );
    if (!r.rowCount) throw err.notFound('Xabar');
    return { ok: true };
  });

  app.get('/v1/ai/messages', async (req) => {
    const p = principal(req);
    const r = await pool.query(
      `select id, role, content, proposal_id, meta, feedback, created_at from chat_messages
        where user_id=$1 order by created_at desc limit 60`, [p.userId],
    );
    return { messages: r.rows.reverse() };
  });

  /** "AI men haqimda nimalarni biladi?" */
  app.get('/v1/ai/context', async (req) => {
    const p = principal(req);
    const facts = await pool.query(
      `select f.id, f.category, f.label, f.value, f.confidence, f.valid_from, f.valid_to, f.share_with_ai,
              f.origin_id, o.label as origin_label, o.kind as origin_kind
         from profile_facts f left join origins o on o.id = f.origin_id
        where f.user_id=$1 order by f.updated_at desc`, [p.userId],
    );
    const consents = await pool.query('select scope, granted, updated_at from consents where user_id=$1', [p.userId]);
    const ctx = await buildAiContext(pool, p.userId, p.timezone);
    return {
      facts: facts.rows, consents: consents.rows,
      sentToAi: {
        factCount: ctx.facts.length,
        hasPlan: !!ctx.snapshot,
        actionCount: ctx.snapshot?.actions.length ?? 0,
        statsPeriodDays: 14,
        grantedScopes: ctx.granted,
      },
      withheldFromAi: ctx.withheld,
      declinedPatterns: ctx.declinedPatterns,
    };
  });

  app.post('/v1/ai/context/facts', async (req, reply) => {
    const p = principal(req);
    const body = z.object({
      category: z.enum(['work', 'equipment', 'preference', 'temporary', 'health', 'schedule', 'other']),
      label: z.string().min(1).max(120), value: z.string().min(1).max(500),
      validFrom: isoDate.optional(), validTo: isoDate.optional(), shareWithAi: z.boolean().default(true),
    }).parse(req.body);
    const r = await pool.query(
      `insert into profile_facts (user_id, category, label, value, confidence, valid_from, valid_to, share_with_ai)
       values ($1,$2,$3,$4,'user_confirmed',$5,$6,$7) returning *`,
      [p.userId, body.category, body.label, body.value, body.validFrom ?? null, body.validTo ?? null, body.shareWithAi],
    );
    return reply.status(201).send({ fact: r.rows[0] });
  });

  app.patch('/v1/ai/context/facts/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({
      value: z.string().max(500).optional(), shareWithAi: z.boolean().optional(),
      validTo: isoDate.nullish(), confidence: z.enum(['user_confirmed', 'ai_inferred']).optional(),
    }).parse(req.body);
    const r = await pool.query(
      `update profile_facts set value=coalesce($3,value), share_with_ai=coalesce($4,share_with_ai),
              valid_to = case when $5::boolean then $6::date else valid_to end,
              confidence=coalesce($7,confidence), updated_at=now()
        where id=$1 and user_id=$2 returning *`,
      [id, p.userId, body.value ?? null, body.shareWithAi ?? null, body.validTo !== undefined, body.validTo ?? null, body.confidence ?? null],
    );
    if (!r.rows[0]) throw err.notFound('Fakt');
    return { fact: r.rows[0] };
  });

  app.delete('/v1/ai/context/facts/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    await pool.query('delete from profile_facts where id=$1 and user_id=$2', [id, p.userId]);
    return { ok: true };
  });

  app.post('/v1/ai/review', async (req) => {
    const p = principal(req);
    const body = z.object({ planId: z.uuid(), periodFrom: isoDate.optional() }).parse(req.body);
    return weeklyReview({ userId: p.userId, timezone: p.timezone }, body.planId, body.periodFrom);
  });

  app.get('/v1/ai/usage', async (req) => {
    const p = principal(req);
    const r = await pool.query(
      `select on_date, kind, request_count, tokens_in, tokens_out from ai_usage
        where user_id=$1 and on_date >= current_date - 30 order by on_date desc`, [p.userId],
    );
    return { usage: r.rows };
  });
}
