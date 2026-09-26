import Fastify, { type FastifyInstance } from 'fastify';
import cors from '@fastify/cors';
import formbody from '@fastify/formbody';
import rateLimit from '@fastify/rate-limit';
import { config } from './lib/config.js';
import { installErrorHandler } from './api/util.js';
import { authRoutes } from './api/auth-routes.js';
import { planRoutes } from './api/plan-routes.js';
import { recordRoutes } from './api/record-routes.js';
import { proposalRoutes } from './api/proposal-routes.js';
import { importRoutes } from './api/import-routes.js';
import { aiRoutes } from './api/ai-routes.js';
import { settingsRoutes } from './api/settings-routes.js';
import { oauthRoutes } from './api/oauth-routes.js';
import { mcpRoutes } from './mcp/server.js';
import { aiStatus } from './ai/index.js';
import { pool } from './db/pool.js';

export async function buildApp(): Promise<FastifyInstance> {
  const app = Fastify({
    // Maxfiy ma'lumot loglarga chiqmasligi uchun so'rov tanasi loglanmaydi.
    logger: config.env === 'test' ? false : { level: process.env.LOG_LEVEL ?? 'info' },
    bodyLimit: 2 * 1024 * 1024,
    // Standart o'chiq: aks holda mijoz X-Forwarded-For bilan IP limitini aylanib o'tadi.
    trustProxy: config.trustProxy,
  });

  // Mobil ilova CORS ga muhtoj emas; brauzer manbalari faqat aniq ro'yxatdan.
  await app.register(cors, { origin: config.corsOrigins.length ? config.corsOrigins : false });
  // OAuth rozilik formasi x-www-form-urlencoded yuboradi.
  await app.register(formbody);
  await app.register(rateLimit, { max: 300, timeWindow: '1 minute' });
  installErrorHandler(app);

  app.addHook('onSend', async (_req, reply) => {
    reply.header('x-content-type-options', 'nosniff');
    if (!reply.hasHeader('x-frame-options')) reply.header('x-frame-options', 'DENY');
    if (!reply.hasHeader('referrer-policy')) reply.header('referrer-policy', 'no-referrer');
    if (config.publicUrl.startsWith('https://')) reply.header('strict-transport-security', 'max-age=31536000');
  });

  // Ochiq yo'l: muhit va model nomi oshkor qilinmaydi (batafsili `/v1/ai/status` da, token bilan).
  app.get('/health', async () => ({ ok: true, ai: { available: aiStatus().available } }));
  // Readiness: DB ga ulanib bo'lmasa 503 — load balancer trafikni bu nusxaga yubormaydi.
  app.get('/health/ready', async (_req, reply) => {
    try {
      await pool.query('select 1');
      return { ok: true, db: true };
    } catch {
      return reply.status(503).send({ ok: false, db: false });
    }
  });

  await app.register(authRoutes);
  await app.register(planRoutes);
  await app.register(recordRoutes);
  await app.register(proposalRoutes);
  await app.register(importRoutes);
  await app.register(aiRoutes);
  await app.register(settingsRoutes);
  await app.register(oauthRoutes);
  await app.register(mcpRoutes);

  return app;
}
