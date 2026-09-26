import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/streamableHttp.js';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { principalFromToken, requireScope, type Principal } from '../lib/auth.js';
import { config, mcpResource } from '../lib/config.js';
import { loadSnapshot } from '../db/plan-repo.js';
import { loadOccurrenceRecords } from '../db/stats-repo.js';
import { summarize, weeklySeries } from '../domain/stats.js';
import { addDays, todayIn } from '../domain/dates.js';
import { createProposal, dailyCapacity } from '../domain/proposal-service.js';
import { planOps } from '../domain/plan-ops.js';
import { startImport } from '../ai/import-service.js';
import { isoDate } from '../domain/types.js';
import { DomainError } from '../domain/errors.js';
import { domainAllowed, filterSnapshot, loadConsents, withheldDomains } from '../ai/consent.js';

/** MCP javoblarida ma'lumot qachon serverga sinxronlanganini ko'rsatamiz. */
async function syncInfo(userId: string) {
  const r = await pool.query('select last_push_at, server_data_as_of from sync_state where user_id=$1', [userId]);
  return {
    serverDataAsOf: r.rows[0]?.server_data_as_of ?? null,
    lastDeviceSyncAt: r.rows[0]?.last_push_at ?? null,
    note: 'MCP telefondagi lokal bazani ko‘rmaydi; faqat serverga sinxronlangan ma’lumot.',
  };
}

async function resolvePlan(userId: string, planId?: string) {
  const r = planId
    ? await pool.query('select id, title, current_version_id from plans where id=$1 and user_id=$2', [planId, userId])
    : await pool.query('select id, title, current_version_id from plans where user_id=$1 order by updated_at desc limit 1', [userId]);
  return r.rows[0] ?? null;
}

const ok = (data: unknown) => ({ content: [{ type: 'text' as const, text: JSON.stringify(data, null, 2) }] });
const fail = (message: string, detail?: unknown) => ({
  isError: true, content: [{ type: 'text' as const, text: JSON.stringify({ error: message, detail }, null, 2) }],
});

/** Faqat foydalanuvchiga mo'ljallangan (domen) xabarlar tashqariga chiqadi; ichki xato matni yashiriladi. */
function failFrom(e: unknown) {
  if (e instanceof DomainError) return fail(e.message, e.detail);
  if (e instanceof z.ZodError) return fail('Kiritilgan ma’lumot noto‘g‘ri', e.issues.slice(0, 6));
  return fail('Ichki xato');
}

/** MCP ham ilovadagi "Ma'lumot ulashish" ruxsatlariga bo'ysunadi: tashqi AI ham AI. */
const WITHHELD_NOTE = 'Foydalanuvchi ruxsat bermagan sohalar berilmadi (Sozlamalar → Ma’lumot ulashish).';

/** Har so'rov uchun alohida server: foydalanuvchi TOKENDAN aniqlanadi, argumentdagi IDga ishonilmaydi. */
export function buildMcpServer(p: Principal): McpServer {
  const server = new McpServer(
    { name: 'stride', version: '0.1.0' },
    { capabilities: { tools: {} }, instructions: 'Stride reja ilovasi. O‘zgarishlar faqat taklif sifatida yuboriladi; foydalanuvchi tasdiqlaydi.' },
  );

  server.registerTool('get_plan', {
    title: 'Rejani o‘qish',
    description: 'Foydalanuvchining joriy reja versiyasini (bosqichlar va amallar bilan) qaytaradi.',
    inputSchema: { planId: z.string().uuid().optional().describe('Ixtiyoriy; berilmasa oxirgi reja') },
    annotations: { readOnlyHint: true },
  }, async ({ planId }) => {
    try {
      requireScope(p, 'plan:read');
      const plan = await resolvePlan(p.userId, planId);
      if (!plan?.current_version_id) return fail('Reja topilmadi');
      const consents = await loadConsents(pool, p.userId);
      const f = filterSnapshot(await loadSnapshot(pool, plan.id, plan.current_version_id), consents);
      return ok({
        plan: { id: plan.id, title: plan.title }, snapshot: f.snapshot,
        ...(f.hiddenActions ? { withheld: { actions: f.hiddenActions, phases: f.hiddenPhases, domains: withheldDomains(consents), note: WITHHELD_NOTE } } : {}),
        sync: await syncInfo(p.userId),
      });
    } catch (e) { return failFrom(e); }
  });

  server.registerTool('get_progress_summary', {
    title: 'Bajarish statistikasi',
    description: 'Davr bo‘yicha deterministik hisoblangan statistika. Raqamlar ilova tomonidan hisoblanadi.',
    inputSchema: {
      planId: z.string().uuid().optional(),
      from: z.string().optional().describe('YYYY-MM-DD'),
      to: z.string().optional().describe('YYYY-MM-DD'),
    },
    annotations: { readOnlyHint: true },
  }, async ({ planId, from, to }) => {
    try {
      requireScope(p, 'progress:read');
      const today = todayIn(p.timezone);
      const f = from ? isoDate.parse(from) : addDays(today, -27);
      const t = to ? isoDate.parse(to) : today;
      const plan = await resolvePlan(p.userId, planId);
      const consents = await loadConsents(pool, p.userId);
      const all = await loadOccurrenceRecords(pool, p.userId, f, t, plan?.id);
      const records = all.filter((r) => domainAllowed(r.domain, consents));
      return ok({
        summary: summarize(records, f, t, today),
        weeklySeries: weeklySeries(records, f, t, today),
        ...(records.length < all.length ? { withheld: { domains: withheldDomains(consents), note: WITHHELD_NOTE } } : {}),
        sync: await syncInfo(p.userId),
      });
    } catch (e) { return failFrom(e); }
  });

  server.registerTool('get_action_sources', {
    title: 'Amal manbalari',
    description: 'Amalning kelib chiqishi (qaysi matn parchasi) va daliliy asoslarini qaytaradi.',
    inputSchema: { actionStableKey: z.string().min(1), planId: z.string().uuid().optional() },
    annotations: { readOnlyHint: true },
  }, async ({ actionStableKey, planId }) => {
    try {
      requireScope(p, 'sources:read');
      const plan = await resolvePlan(p.userId, planId);
      if (!plan?.current_version_id) return fail('Reja topilmadi');
      const a = await pool.query(
        `select a.stable_key, a.title, a.domain, a.origin_id, a.evidence_claim_ids, a.review_condition,
                o.kind as origin_kind, o.label as origin_label, o.excerpt_start, o.excerpt_end, d.content
           from action_definitions a
           left join origins o on o.id = a.origin_id
           left join raw_documents d on d.id = o.raw_document_id
          where a.plan_version_id=$1 and a.stable_key=$2 and a.user_id=$3`,
        [plan.current_version_id, actionStableKey, p.userId],
      );
      if (!a.rows[0]) return fail('Amal topilmadi');
      const row = a.rows[0];
      if (!domainAllowed(row.domain, await loadConsents(pool, p.userId))) return fail(WITHHELD_NOTE);
      const claims = row.evidence_claim_ids?.length
        ? (await pool.query(
            `select e.claim_text, e.strength, s.title, s.url, s.status, s.checked_on
               from evidence_claims e left join sources s on s.id = e.source_id
              where e.id = any($1) and e.user_id=$2`, [row.evidence_claim_ids, p.userId])).rows
        : [];
      return ok({
        action: { stableKey: row.stable_key, title: row.title, reviewCondition: row.review_condition },
        origin: row.origin_id ? {
          kind: row.origin_kind, label: row.origin_label,
          excerpt: row.content ? String(row.content).slice(row.excerpt_start ?? 0, row.excerpt_end ?? 0) : null,
        } : null,
        evidenceClaims: claims,
        note: 'Havola borligi tavsiyani ilmiy tasdiqlangan qilmaydi; strength maydoniga qarang.',
        sync: await syncInfo(p.userId),
      });
    } catch (e) { return failFrom(e); }
  });

  server.registerTool('propose_plan_import', {
    title: 'Matndan reja importini taklif qilish',
    description: 'Matnni import navbatiga qo‘yadi. Reja AVTOMATIK yaratilmaydi — foydalanuvchi ilovada tekshirib tasdiqlaydi.',
    inputSchema: {
      content: z.string().min(1).max(200_000),
      mime: z.enum(['text/plain', 'text/markdown', 'application/json']).default('text/plain'),
      sourceLabel: z.string().max(200).optional(),
    },
  }, async ({ content, mime, sourceLabel }) => {
    try {
      requireScope(p, 'proposal:write');
      const out = await startImport({ userId: p.userId, content, mime, sourceLabel: sourceLabel ?? 'MCP mijozi' });
      return ok({
        importId: out.importId, duplicate: out.duplicate, status: out.status,
        message: out.duplicate
          ? 'Bu matn avval import qilingan; dublikat yaratilmadi.'
          : 'Import qoralamasi yaratildi. Foydalanuvchi ilovada tekshirib faollashtiradi.',
      });
    } catch (e) { return failFrom(e); }
  });

  server.registerTool('propose_plan_patch', {
    title: 'Reja o‘zgarishini taklif qilish',
    description: 'Rejaga o‘zgarish TAKLIF qiladi. Hech narsa darhol qo‘llanmaydi; foydalanuvchi qabul qilishi kerak.',
    inputSchema: {
      planId: z.string().uuid().optional(),
      baseVersionId: z.string().uuid().describe('get_plan qaytargan snapshot.versionId'),
      title: z.string().min(1).max(200),
      summary: z.string().min(1).max(2000),
      rationale: z.string().max(4000).optional(),
      assumptions: z.array(z.string().max(500)).default([]),
      scope: z.enum(['today', 'future_occurrences', 'phase_rule']).default('future_occurrences'),
      effectiveFrom: z.string().optional().describe('YYYY-MM-DD'),
      ops: z.array(z.record(z.string(), z.unknown())).min(1).max(50),
      unverifiedClaims: z.array(z.object({ claim: z.string(), reason: z.string() })).default([]),
    },
  }, async (args) => {
    try {
      requireScope(p, 'proposal:write');
      const plan = await resolvePlan(p.userId, args.planId);
      if (!plan) return fail('Reja topilmadi');
      const parsedOps = planOps.safeParse(args.ops);
      if (!parsedOps.success) {
        return fail('ops domen sxemasiga mos emas', parsedOps.error.issues.slice(0, 6));
      }
      const created = await createProposal(pool, {
        userId: p.userId, timezone: p.timezone, origin: 'mcp',
        originClient: p.clientId ?? 'mcp', dailyCapacityMin: await dailyCapacity(pool, p.userId),
      }, {
        planId: plan.id, baseVersionId: args.baseVersionId, title: args.title, summary: args.summary,
        rationale: args.rationale, assumptions: args.assumptions, evidenceClaimIds: [], sourceIds: [],
        scope: args.scope, effectiveFrom: args.effectiveFrom ? isoDate.parse(args.effectiveFrom) : undefined,
        ops: parsedOps.data, unverifiedClaims: args.unverifiedClaims,
      });
      return ok({
        proposalId: created.id, status: created.status, warnings: created.warnings, diff: created.diff,
        message: created.status === 'stale'
          ? 'Reja shu orada yangilangan: taklif eskirgan deb belgilandi va qo‘llanmaydi. get_plan ni qayta chaqiring.'
          : 'Taklif foydalanuvchiga yuborildi. Tasdiqlanmaguncha reja o‘zgarmaydi.',
      });
    } catch (e) { return failFrom(e); }
  });

  return server;
}

export async function mcpRoutes(app: FastifyInstance) {
  app.addContentTypeParser('application/json', { parseAs: 'string' }, (_req, body, done) => {
    try { done(null, body ? JSON.parse(body as string) : undefined); } catch (e) { done(e as Error, undefined); }
  });

  app.all('/mcp', async (req, reply) => {
    const auth = req.headers.authorization;
    const token = auth?.toLowerCase().startsWith('bearer ') ? auth.slice(7).trim() : null;
    const principal = token ? await principalFromToken(token) : null;
    // MCP spec: DNS rebinding himoyasi — brauzerdan kelgan so'rov faqat ruxsat etilgan manbadan.
    const origin = req.headers.origin;
    if (origin && origin !== new URL(config.publicUrl).origin && !config.corsOrigins.includes(origin)) {
      return reply.status(403).send({ error: 'forbidden_origin' });
    }
    // RFC 8707: boshqa resurs uchun berilgan token bu yerda qabul qilinmaydi.
    if (!principal || principal.kind !== 'mcp' || (principal.audience !== null && principal.audience !== mcpResource())) {
      return reply
        .header('WWW-Authenticate', `Bearer resource_metadata="${config.publicUrl}/.well-known/oauth-protected-resource"`)
        .status(401)
        .send({ error: 'unauthorized', message: 'MCP tokeni talab qilinadi' });
    }
    if (!principal.consentOk) {
      return reply.status(403).send({ error: 'privacy_consent_required', message: 'Foydalanuvchi ilovada maxfiylik siyosatiga rozilik bermagan' });
    }
    const server = buildMcpServer(principal);
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined });
    reply.raw.on('close', () => { void transport.close(); void server.close(); });
    await server.connect(transport);
    await transport.handleRequest(req.raw, reply.raw, req.body);
    return reply;
  });
}
