import type { FastifyRequest } from 'fastify';
import { pool } from '../db/pool.js';
import { tokenHash } from './crypto.js';
import { PRIVACY_VERSION } from './privacy.js';
import { DomainError, err } from '../domain/errors.js';

export interface Principal {
  userId: string;
  timezone: string;
  kind: 'mobile' | 'mcp';
  grantId: string;
  clientId: string | null;
  scopes: string[];
  /** RFC 8707 auditoriyasi; eski MCP tokenlarida bo'sh. */
  audience: string | null;
  /** Joriy maxfiylik siyosatiga aniq rozilik berilgan (GDPR 9-modda). */
  consentOk: boolean;
}

export const MCP_SCOPES = [
  'plan:read', 'progress:read', 'sources:read', 'proposal:write', 'record:write',
] as const;
export type McpScope = (typeof MCP_SCOPES)[number];

/** Mobil sessiya muddati (kun); har foydalanishda uzayadi. */
export const MOBILE_TOKEN_DAYS = 60;

export function bearerOf(req: FastifyRequest): string | null {
  const h = req.headers.authorization;
  if (!h || !h.toLowerCase().startsWith('bearer ')) return null;
  return h.slice(7).trim();
}

/** Foydalanuvchi faqat token orqali aniqlanadi. Argumentdagi user id hech qachon ishonchli emas. */
export async function principalFromToken(token: string): Promise<Principal | null> {
  const r = await pool.query(
    `select g.id, g.user_id, g.kind, g.client_id, g.scopes, g.audience, u.timezone,
            (u.privacy_version = $2 and u.special_data_consent_at is not null) as consent_ok
       from access_grants g join users u on u.id = g.user_id
      where g.token_hash = $1 and g.revoked_at is null
        and (g.expires_at is null or g.expires_at > now())
        and u.deleted_at is null`,
    [tokenHash(token), PRIVACY_VERSION],
  );
  const row = r.rows[0];
  if (!row) return null;
  // Mobil sessiya har foydalanishda uzayadi; MCP tokeni muddati qat'iy.
  void pool.query(
    `update access_grants set last_used_at = now(),
            expires_at = case when kind = 'mobile' then now() + make_interval(days => $2) else expires_at end
      where id = $1`, [row.id, MOBILE_TOKEN_DAYS],
  ).catch(() => {});
  return { userId: row.user_id, timezone: row.timezone, kind: row.kind, grantId: row.id, clientId: row.client_id, scopes: row.scopes, audience: row.audience ?? null,
    consentOk: row.consent_ok === true };
}

export async function requirePrincipal(req: FastifyRequest, kind?: Principal['kind']): Promise<Principal> {
  const t = bearerOf(req);
  // 401 — sessiya yo'q yoki tugagan (mijoz qayta kirishga yuboradi); 403 — token bor, lekin huquq yetmaydi.
  if (!t) throw new DomainError('unauthorized', 'Token yo‘q', 401);
  const p = await principalFromToken(t);
  if (!p) throw new DomainError('unauthorized', 'Sessiya tugagan yoki bekor qilingan. Qayta kiring.', 401);
  if (kind && p.kind !== kind) {
    // MCP tokeni hisob egasining ilovasi o'rniga ishlata olmaydi:
    // tashqi AI uchun yagona yuza — `/mcp`.
    throw err.forbidden(
      kind === 'mobile'
        ? 'Bu yo‘l hisob egasining ilovasi uchun. Tashqi AI yordamchisi /mcp yuzasidan foydalanadi.'
        : `Token turi mos emas: ${kind} kutilgan`,
    );
  }
  return p;
}

export function requireScope(p: Principal, scope: McpScope) {
  if (p.kind === 'mobile') return; // mobil hisob egasining to'liq huquqi
  if (!p.scopes.includes(scope)) throw err.forbidden(`Ruxsat yetarli emas: ${scope}`);
}
