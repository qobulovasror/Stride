import type { FastifyInstance } from 'fastify';
import { createHash, createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { config, mcpResource } from '../lib/config.js';
import { newToken, tokenHash } from '../lib/crypto.js';
import { checkCredentials } from '../lib/login-guard.js';
import { authRateLimit } from './auth-routes.js';
import { MCP_SCOPES } from '../lib/auth.js';
import { err } from '../domain/errors.js';
import { audit } from '../domain/proposal-service.js';

const SCOPE_LABELS: Record<string, string> = {
  'plan:read': 'Rejangizni o‘qish',
  'progress:read': 'Bajarish statistikangizni o‘qish',
  'sources:read': 'Amal manbalari va kelib chiqishini o‘qish',
  'proposal:write': 'O‘zgarish TAKLIF qilish (avtomatik qo‘llanmaydi)',
  'record:write': 'Siz aytgan natijani qayd qilish',
};

function s256(v: string) {
  return createHash('sha256').update(v).digest('base64url');
}

function esc(s: string) {
  return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
}

/** Rozilik sahifasi boshqa saytga ramka ichida qo'yilmaydi (clickjacking). */
const PAGE_HEADERS = {
  'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'",
  'x-frame-options': 'DENY',
  'referrer-policy': 'no-referrer',
  'cache-control': 'no-store',
};

const FORM_TTL_MS = 10 * 60 * 1000;
/** OAuth 2.1: access token qisqa, uzoq muddat refresh token rotatsiyasi bilan. */
const ACCESS_TTL_SEC = 3600;
const REFRESH_TTL_DAYS = 90;



/** Forma maydonlari GET da tekshirilgan qiymatlarga bog'lanadi; POST da o'zgartirib bo'lmaydi. */
function formSig(f: { client_id: string; redirect_uri: string; code_challenge: string; state: string; resource: string; exp: string }) {
  return createHmac('sha256', config.tokenPepper)
    .update(['oauth-form', f.client_id, f.redirect_uri, f.code_challenge, f.state, f.resource, f.exp].join('\n'))
    .digest('base64url');
}

function sigValid(f: Parameters<typeof formSig>[0] & { sig: string }): boolean {
  const a = Buffer.from(formSig(f)), b = Buffer.from(f.sig);
  return a.length === b.length && timingSafeEqual(a, b) && Number(f.exp) > Date.now();
}

/**
 * RFC 8252 / RFC 9700: https, loopback http yoki ilovaning o'z sxemasi.
 * `javascript:`, `data:` va tashqi http manzillar qabul qilinmaydi.
 */
export function redirectUriAllowed(raw: string): boolean {
  let u: URL;
  try { u = new URL(raw); } catch { return false; }
  if (u.hash) return false;
  if (u.protocol === 'https:') return true;
  if (u.protocol === 'http:') return ['127.0.0.1', 'localhost', '[::1]'].includes(u.hostname);
  return /^[a-z][a-z0-9+.-]*\.[a-z0-9+.-]+:$/.test(u.protocol);
}

function errorPage(reply: import('fastify').FastifyReply, status: number, msg: string) {
  return reply.status(status).headers(PAGE_HEADERS).type('text/html; charset=utf-8')
    .send(`<p style="font:16px system-ui">${esc(msg)}</p>`);
}

function tokenResponse(access: string, refresh: string, scopes: string[]) {
  return {
    access_token: access, token_type: 'Bearer', expires_in: ACCESS_TTL_SEC,
    refresh_token: refresh, scope: scopes.join(' '),
  };
}

export async function oauthRoutes(app: FastifyInstance) {
  app.get('/.well-known/oauth-protected-resource', async () => ({
    resource: `${config.publicUrl}/mcp`,
    authorization_servers: [config.publicUrl],
    scopes_supported: [...MCP_SCOPES],
    bearer_methods_supported: ['header'],
  }));

  app.get('/.well-known/oauth-authorization-server', async () => ({
    issuer: config.publicUrl,
    authorization_endpoint: `${config.publicUrl}/oauth/authorize`,
    token_endpoint: `${config.publicUrl}/oauth/token`,
    registration_endpoint: `${config.publicUrl}/oauth/register`,
    revocation_endpoint: `${config.publicUrl}/oauth/revoke`,
    scopes_supported: [...MCP_SCOPES],
    response_types_supported: ['code'],
    grant_types_supported: ['authorization_code', 'refresh_token'],
    code_challenge_methods_supported: ['S256'],
    token_endpoint_auth_methods_supported: ['none'],
  }));

  /** Dinamik mijoz ro'yxati (RFC 7591 ning kerakli qismi). */
  app.post('/oauth/register', { config: authRateLimit() }, async (req, reply) => {
    const body = z.object({
      client_name: z.string().min(1).max(120).default('MCP client'),
      redirect_uris: z.array(z.url()).min(1).max(5),
    }).parse(req.body);
    if (!body.redirect_uris.every(redirectUriAllowed)) {
      return reply.status(400).send({ error: 'invalid_redirect_uri', error_description: 'https, loopback http yoki ilova sxemasi kerak' });
    }
    const id = `cli_${randomBytes(12).toString('base64url')}`;
    await pool.query('insert into oauth_clients (id, name, redirect_uris, is_public) values ($1,$2,$3,true)',
      [id, body.client_name, body.redirect_uris]);
    return reply.status(201).send({
      client_id: id, client_name: body.client_name, redirect_uris: body.redirect_uris,
      token_endpoint_auth_method: 'none', grant_types: ['authorization_code'], response_types: ['code'],
    });
  });

  app.get('/oauth/authorize', async (req, reply) => {
    const q = z.object({
      client_id: z.string(), redirect_uri: z.url(), state: z.string().optional(),
      code_challenge: z.string().min(20), code_challenge_method: z.literal('S256'),
      scope: z.string().default('plan:read progress:read'),
      resource: z.string().optional(),
    }).parse(req.query);
    if (q.resource !== undefined && q.resource !== mcpResource()) throw err.invalid('invalid_target: resource bu server emas');
    const c = await pool.query('select id, name, redirect_uris from oauth_clients where id=$1', [q.client_id]);
    if (!c.rows[0]) throw err.invalid('Mijoz topilmadi');
    if (!c.rows[0].redirect_uris.includes(q.redirect_uri) || !redirectUriAllowed(q.redirect_uri)) {
      throw err.invalid('redirect_uri ro‘yxatda yo‘q yoki ruxsat etilmagan');
    }
    const requested = q.scope.split(/\s+/).filter((s) => (MCP_SCOPES as readonly string[]).includes(s));

    const exp = String(Date.now() + FORM_TTL_MS);
    const sig = formSig({ client_id: q.client_id, redirect_uri: q.redirect_uri, code_challenge: q.code_challenge, state: q.state ?? '', resource: q.resource ?? '', exp });
    const host = new URL(q.redirect_uri);
    const rows = requested.map((s) => `
      <label class="scope"><input type="checkbox" name="scope" value="${esc(s)}" checked>
        <span><b>${esc(SCOPE_LABELS[s] ?? s)}</b><small>${esc(s)}</small></span></label>`).join('');

    return reply.headers(PAGE_HEADERS).type('text/html; charset=utf-8').send(`<!doctype html><html lang="uz"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Stride — AI yordamchisini ulash</title>
<style>
:root{--bg:#F5F5EF;--card:#FFFEF9;--text:#222C25;--muted:#59655B;--accent:#31583E}
@media (prefers-color-scheme:dark){:root{--bg:#171D19;--card:#232B25;--text:#ECF1E9;--muted:#B8C2B8;--accent:#B4D3A4}}
body{margin:0;background:var(--bg);color:var(--text);font:16px/1.5 system-ui,sans-serif;display:grid;place-items:center;min-height:100vh}
.card{background:var(--card);max-width:460px;width:92%;padding:24px;border-radius:20px;box-shadow:0 1px 3px #0001}
h1{font-size:22px;margin:0 0 4px}p{color:var(--muted);margin:0 0 16px}
.scope{display:flex;gap:10px;align-items:flex-start;padding:10px;border-radius:12px;min-height:48px}
.scope small{display:block;color:var(--muted);font-size:12px}
input[type=email],input[type=password]{width:100%;box-sizing:border-box;padding:12px;margin:6px 0;border:1px solid var(--muted);border-radius:12px;background:transparent;color:var(--text);font-size:16px}
button{width:100%;min-height:52px;border:0;border-radius:14px;background:var(--accent);color:var(--card);font-size:16px;font-weight:600;margin-top:12px;cursor:pointer}
button.ghost{background:transparent;color:var(--muted);border:1px solid var(--muted)}
.note{font-size:13px;color:var(--muted);margin-top:14px}
</style></head><body><div class="card">
<h1>${esc(c.rows[0].name)} ulanmoqchi</h1>
<p>Quyidagi ruxsatlarni bering. Ulanishni keyin sozlamalardan bekor qilishingiz mumkin.</p>
<p class="note">Ruxsatdan keyin qaytish manzili: <b>${esc(host.protocol === 'https:' || host.protocol === 'http:' ? host.host : host.protocol)}</b></p>
<form method="post" action="/oauth/authorize/decision">
  <input type="hidden" name="client_id" value="${esc(q.client_id)}">
  <input type="hidden" name="redirect_uri" value="${esc(q.redirect_uri)}">
  <input type="hidden" name="state" value="${esc(q.state ?? '')}">
  <input type="hidden" name="code_challenge" value="${esc(q.code_challenge)}">
  <input type="hidden" name="resource" value="${esc(q.resource ?? '')}">
  <input type="hidden" name="exp" value="${exp}">
  <input type="hidden" name="sig" value="${sig}">
  <input type="email" name="email" placeholder="E-pochta" required autocomplete="username">
  <input type="password" name="password" placeholder="Parol" required autocomplete="current-password">
  ${rows}
  <button type="submit" name="decision" value="allow">Ruxsat berish</button>
  <button type="submit" name="decision" value="deny" class="ghost">Bekor qilish</button>
</form>
<p class="note">Yordamchi reja o‘zgarishini faqat <b>taklif</b> qila oladi. O‘zgarish siz tasdiqlamaguncha qo‘llanmaydi.</p>
</div></body></html>`);
  });

  app.post('/oauth/authorize/decision', { config: authRateLimit() }, async (req, reply) => {
    const parsed = z.object({
      client_id: z.string(), redirect_uri: z.url(), state: z.string().default(''),
      code_challenge: z.string().min(20), resource: z.string().default(''), exp: z.string(), sig: z.string(),
      email: z.string().max(320).default(''), password: z.string().max(200).default(''),
      decision: z.enum(['allow', 'deny']),
      scope: z.union([z.string(), z.array(z.string())]).optional(),
    }).safeParse(req.body);
    if (!parsed.success) return errorPage(reply, 400, 'So‘rov noto‘g‘ri. Ulanishni boshidan boshlang.');
    const body = parsed.data;

    // Yo'naltirishdan OLDIN: forma imzosi va mijozning ro'yxatdagi manzili (open redirect).
    if (!sigValid(body)) return errorPage(reply, 400, 'Sahifa eskirgan yoki o‘zgartirilgan. Ulanishni boshidan boshlang.');
    const c = await pool.query('select redirect_uris from oauth_clients where id=$1', [body.client_id]);
    if (!c.rows[0]?.redirect_uris.includes(body.redirect_uri) || !redirectUriAllowed(body.redirect_uri)) return errorPage(reply, 400, 'Mijoz yoki qaytish manzili ro‘yxatda yo‘q.');

    const redirect = new URL(body.redirect_uri);
    if (body.state) redirect.searchParams.set('state', body.state);
    if (body.decision === 'deny') {
      redirect.searchParams.set('error', 'access_denied');
      return reply.redirect(redirect.toString(), 302);
    }

    const login = await checkCredentials(body.email, body.password);
    if ('error' in login) {
      return errorPage(reply, login.error === 'locked' ? 429 : 401, login.error === 'locked'
        ? 'Juda ko‘p noto‘g‘ri urinish. Keyinroq qayta urinib ko‘ring.'
        : 'E-pochta yoki parol noto‘g‘ri. Orqaga qayting va qayta urinib ko‘ring.');
    }
    const scopes = (Array.isArray(body.scope) ? body.scope : body.scope ? [body.scope] : [])
      .filter((s) => (MCP_SCOPES as readonly string[]).includes(s));
    if (!scopes.length) {
      redirect.searchParams.set('error', 'invalid_scope');
      return reply.redirect(redirect.toString(), 302);
    }

    const code = newToken('code');
    await pool.query(
      `insert into oauth_codes (code_hash, client_id, user_id, scopes, redirect_uri, code_challenge, resource, expires_at)
       values ($1,$2,$3,$4,$5,$6,$7, now() + interval '5 minutes')`,
      [tokenHash(code), body.client_id, login.userId, scopes, body.redirect_uri, body.code_challenge, body.resource || null],
    );
    redirect.searchParams.set('code', code);
    return reply.redirect(redirect.toString(), 302);
  });

  app.post('/oauth/token', { config: authRateLimit() }, async (req, reply) => {
    const body = z.discriminatedUnion('grant_type', [
      z.object({
        grant_type: z.literal('authorization_code'),
        code: z.string(), redirect_uri: z.url(), client_id: z.string(),
        code_verifier: z.string().min(20).max(200), resource: z.string().optional(),
      }),
      z.object({
        grant_type: z.literal('refresh_token'),
        refresh_token: z.string(), client_id: z.string(), resource: z.string().optional(),
      }),
    ]).parse(req.body);
    if (body.resource !== undefined && body.resource !== mcpResource()) {
      return reply.status(400).send({ error: 'invalid_target' });
    }

    if (body.grant_type === 'refresh_token') {
      const access = newToken('stx');
      const refresh = newToken('str');
      const h = tokenHash(body.refresh_token);
      // Rotatsiya: eski refresh token bir marta ishlaydi, yangisi beriladi.
      const r = await pool.query(
        `update access_grants
            set token_hash=$3, expires_at=now() + make_interval(secs => $5),
                prev_refresh_hash=refresh_hash, refresh_hash=$4, refreshed_at=now()
          where refresh_hash=$1 and client_id=$2 and kind='mcp' and revoked_at is null
            and refresh_expires_at > now()
          returning scopes`,
        [h, body.client_id, tokenHash(access), tokenHash(refresh), ACCESS_TTL_SEC],
      );
      if (!r.rows[0]) {
        // Ishlatilgan refresh token qayta keldi — o'g'irlangan bo'lishi mumkin: ulanish yopiladi.
        // 30 soniya ichidagi takror — javobi yo'qolgan qayta urinish yoki parallel so'rov: yopilmaydi.
        const reused = await pool.query(
          `update access_grants set revoked_at=now()
            where prev_refresh_hash=$1 and client_id=$2 and revoked_at is null
              and refreshed_at < now() - interval '30 seconds' returning user_id`, [h, body.client_id],
        );
        if (reused.rows[0]) {
          await audit(pool, reused.rows[0].user_id, 'system', 'connection.refresh_reuse', 'oauth_client', body.client_id, {});
        }
        return reply.status(400).send({ error: 'invalid_grant' });
      }
      return tokenResponse(access, refresh, r.rows[0].scopes);
    }

    const r = await pool.query(
      `update oauth_codes set used_at = now()
        where code_hash=$1 and used_at is null and expires_at > now() returning *`, [tokenHash(body.code)],
    );
    const row = r.rows[0];
    if (!row) return reply.status(400).send({ error: 'invalid_grant' });
    if (row.client_id !== body.client_id || row.redirect_uri !== body.redirect_uri) {
      return reply.status(400).send({ error: 'invalid_grant' });
    }
    if (row.resource && body.resource && row.resource !== body.resource) {
      return reply.status(400).send({ error: 'invalid_target' });
    }
    if (s256(body.code_verifier) !== row.code_challenge) {
      return reply.status(400).send({ error: 'invalid_grant', error_description: 'PKCE mos kelmadi' });
    }

    const access = newToken('stx');
    const refresh = newToken('str');
    const client = await pool.query('select name from oauth_clients where id=$1', [row.client_id]);
    await pool.query(
      `insert into access_grants (user_id, client_id, kind, token_hash, scopes, label, audience, expires_at,
                                  refresh_hash, refresh_expires_at)
       values ($1,$2,'mcp',$3,$4,$5,$6, now() + make_interval(secs => $7), $8, now() + make_interval(days => $9))`,
      [row.user_id, row.client_id, tokenHash(access), row.scopes, client.rows[0]?.name ?? row.client_id,
       mcpResource(), ACCESS_TTL_SEC, tokenHash(refresh), REFRESH_TTL_DAYS],
    );
    await audit(pool, row.user_id, 'user', 'connection.grant', 'oauth_client', row.client_id, { scopes: row.scopes });
    return tokenResponse(access, refresh, row.scopes);
  });

  app.post('/oauth/revoke', async (req) => {
    const body = z.object({ token: z.string() }).parse(req.body);
    // RFC 7009: access yoki refresh token — ikkalasi ham butun ulanishni yopadi.
    await pool.query('update access_grants set revoked_at=now() where (token_hash=$1 or refresh_hash=$1) and revoked_at is null',
      [tokenHash(body.token)]);
    return {};
  });
}
