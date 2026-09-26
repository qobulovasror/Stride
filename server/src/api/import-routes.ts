import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { activateDecisions, activateImport, startImport } from '../ai/import-service.js';
import { err } from '../domain/errors.js';
import { detectSafety } from '../domain/safety.js';

export async function importRoutes(app: FastifyInstance) {
  app.addHook('preHandler', authHook);

  app.post('/v1/imports', async (req, reply) => {
    const p = principal(req);
    const body = z.object({
      content: z.string().min(1).max(400_000),
      mime: z.enum(['text/plain', 'text/markdown', 'application/json']).default('text/plain'),
      sourceLabel: z.string().max(200).optional(),
    }).parse(req.body);
    const out = await startImport({ userId: p.userId, ...body });
    return reply.status(out.duplicate ? 200 : 201).send(out);
  });

  app.get('/v1/imports', async (req) => {
    const p = principal(req);
    const r = await pool.query(
      `select i.id, i.status, i.ai_provider, i.ai_model, i.error, i.plan_id, i.created_at, i.activated_at,
              d.source_label, length(d.content) as content_length
         from import_sessions i join raw_documents d on d.id = i.raw_document_id
        where i.user_id=$1 order by i.created_at desc limit 50`, [p.userId],
    );
    return { imports: r.rows };
  });

  app.get('/v1/imports/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `select i.*, d.content, d.source_label, d.mime from import_sessions i
         join raw_documents d on d.id=i.raw_document_id where i.id=$1 and i.user_id=$2`, [id, p.userId],
    );
    if (!r.rows[0]) throw err.notFound('Import');
    const x = r.rows[0];
    return {
      id: x.id, status: x.status, error: x.error, planId: x.plan_id,
      provider: x.ai_provider, model: x.ai_model,
      // Asl matn saqlanadi va har bir obyekt uning parchasiga bog'langan.
      rawText: x.content, sourceLabel: x.source_label, mime: x.mime,
      extraction: x.extraction, unmapped: x.unmapped_segments, decisions: x.decisions,
      // Matnda og'riq/ochlik kabi xavfli ko'rsatma bo'lsa, faollashtirishdan oldin ogohlantiriladi.
      safety: detectSafety(String(x.content ?? '')),
    };
  });

  app.post('/v1/imports/:id/activate', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const decisions = activateDecisions.parse(req.body ?? {});
    return activateImport({ userId: p.userId, timezone: p.timezone }, id, decisions);
  });

  app.get('/v1/knowledge', async (req) => {
    const p = principal(req);
    const q = z.object({ q: z.string().max(200).optional(), actionKey: z.string().max(80).optional() }).parse(req.query);
    const r = await pool.query(
      `select distinct k.id, k.title, k.body, k.tags, k.origin_id, k.created_at,
              array_remove(array_agg(l.action_stable_key), null) as action_keys
         from knowledge_cards k
         left join knowledge_links l on l.knowledge_card_id = k.id
        where k.user_id=$1 and k.archived_at is null
          and ($2::text is null or k.title ilike '%'||$2||'%' or k.body ilike '%'||$2||'%')
          and ($3::text is null or l.action_stable_key = $3)
        group by k.id order by k.created_at desc limit 200`,
      [p.userId, q.q ?? null, q.actionKey ?? null],
    );
    return { cards: r.rows };
  });

  app.get('/v1/origins/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `select o.*, d.content, d.source_label from origins o
         left join raw_documents d on d.id=o.raw_document_id where o.id=$1 and o.user_id=$2`, [id, p.userId],
    );
    if (!r.rows[0]) throw err.notFound('Kelib chiqish');
    const o = r.rows[0];
    return {
      id: o.id, kind: o.kind, label: o.label, occurredOn: o.occurred_on, note: o.note,
      excerpt: o.content && o.excerpt_start !== null ? String(o.content).slice(o.excerpt_start, o.excerpt_end) : null,
      sourceLabel: o.source_label,
    };
  });
}
