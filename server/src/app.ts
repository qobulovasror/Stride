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
import { aiProvider } from './ai/index.js';

export async function buildApp(): Promise<FastifyInstance> {
  const app = Fastify({
    // Maxfiy ma'lumot loglarga chiqmasligi uchun so'rov tanasi loglanmaydi.
    logger: config.env === 'test' ? false : { level: process.env.LOG_LEVEL ?? 'info' },
    bodyLimit: 2 * 1024 * 1024,
    trustProxy: true,
  });

  await app.register(cors, { origin: true });
  // OAuth rozilik formasi x-www-form-urlencoded yuboradi.
  await app.register(formbody);
  await app.register(rateLimit, { max: 300, timeWindow: '1 minute' });
  installErrorHandler(app);

  app.get('/health', async () => {
    const p = aiProvider();
    return { ok: true, env: config.env, ai: { provider: p.name, model: p.model || null, isRealProvider: p.isReal } };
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
