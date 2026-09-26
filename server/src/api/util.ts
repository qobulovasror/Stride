import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { ZodError } from 'zod';
import { DomainError } from '../domain/errors.js';
import { AiUnavailableError } from '../ai/provider.js';
import { requirePrincipal, type Principal } from '../lib/auth.js';

declare module 'fastify' {
  interface FastifyRequest { principal?: Principal }
}

/**
 * `/v1/*` — hisob egasining ilovasi uchun. MCP tokeni bu yerga kira olmaydi;
 * tashqi AI uchun yagona yuza `/mcp` va u yerda har vosita `requireScope` chaqiradi.
 */
export async function authHook(req: FastifyRequest) {
  req.principal = await requirePrincipal(req, 'mobile');
  // GDPR 9-modda: rozilik bo'lmasa sog'liq/diniy ma'lumot YOZILMAYDI. O'qish, eksport,
  // chiqish, rozilik berish va hisobni o'chirish ochiq qoladi.
  if (!req.principal.consentOk && req.method !== 'GET' && !CONSENT_FREE.has(`${req.method} ${req.routeOptions.url}`)) {
    throw new DomainError('privacy_consent_required', 'Davom etish uchun maxfiylik siyosatiga rozilik bering.', 403);
  }
}

const CONSENT_FREE = new Set([
  'POST /v1/me/privacy-consent', 'POST /v1/auth/logout', 'POST /v1/auth/logout-others',
  'POST /v1/auth/password', 'DELETE /v1/me', 'PUT /v1/consents',
  // Vaqt mintaqasi va ism — sog'liq ma'lumoti emas.
  'PATCH /v1/me',
]);

export function principal(req: FastifyRequest): Principal {
  if (!req.principal) throw new DomainError('forbidden', 'Autentifikatsiya talab qilinadi', 403);
  return req.principal;
}

export function installErrorHandler(app: FastifyInstance) {
  app.setErrorHandler((e, req: FastifyRequest, reply: FastifyReply) => {
    if (e instanceof DomainError) {
      return reply.status(e.status).send({ error: e.code, message: e.message, detail: e.detail });
    }
    if (e instanceof ZodError) {
      return reply.status(400).send({
        error: 'invalid_input', message: 'Kiritilgan ma’lumot noto‘g‘ri',
        detail: e.issues.map((i) => ({ path: i.path.join('.'), message: i.message })),
      });
    }
    if (e instanceof AiUnavailableError) {
      return reply.status(503).send({ error: 'ai_unavailable', message: e.message });
    }
    if ((e as { statusCode?: number }).statusCode === 429) {
      return reply.status(429).send({ error: 'rate_limited', message: 'Juda ko‘p so‘rov' });
    }
    // Maxfiy ma'lumot loglarga chiqmasligi uchun faqat xabar va yo'l yoziladi.
    req.log.error({ err: (e as Error).message, url: req.url }, 'unhandled');
    return reply.status(500).send({ error: 'internal', message: 'Ichki xato' });
  });
}
