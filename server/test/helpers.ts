import './env.js';
import { PRIVACY_VERSION } from '../src/lib/privacy.js';
import { randomUUID } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { buildApp } from '../src/app.js';
import { pool } from '../src/db/pool.js';

export { pool };

let app: FastifyInstance | null = null;

export async function testApp(): Promise<FastifyInstance> {
  if (!app) {
    app = await buildApp();
    await app.ready();
  }
  return app;
}

export async function closeApp() {
  if (app) { await app.close(); app = null; }
}

export interface TestUser { token: string; userId: string; email: string }

/** Ro'yxatdan o'tish uchun majburiy aniq rozilik (GDPR 9-modda). */
export const PRIVACY_CONSENT = { privacyVersion: PRIVACY_VERSION, specialCategoryData: true, ageOver16: true };

export async function newUser(timezone = 'Asia/Tashkent'): Promise<TestUser> {
  const a = await testApp();
  const email = `t-${randomUUID()}@example.com`;
  const res = await a.inject({
    method: 'POST', url: '/v1/auth/register',
    payload: { email, password: 'parol12345', timezone, consent: PRIVACY_CONSENT },
  });
  if (res.statusCode !== 201) throw new Error(`register failed: ${res.body}`);
  const body = res.json();
  return { token: body.token, userId: body.userId, email };
}

export function auth(u: TestUser) {
  return { authorization: `Bearer ${u.token}` };
}

/** Test uchun MCP granti: OAuth oqimini takrorlamasdan token beradi. */
export async function mcpToken(u: TestUser, scopes: string[], clientName = 'Test MCP mijozi'): Promise<string> {
  const { newToken, tokenHash } = await import('../src/lib/crypto.js');
  const clientId = `cli_test_${randomUUID().slice(0, 8)}`;
  await pool.query(
    'insert into oauth_clients (id, name, redirect_uris) values ($1,$2,$3)',
    [clientId, clientName, ['http://127.0.0.1:9999/cb']],
  );
  const token = newToken('stx');
  await pool.query(
    `insert into access_grants (user_id, client_id, kind, token_hash, scopes, label)
     values ($1,$2,'mcp',$3,$4,$5)`,
    [u.userId, clientId, tokenHash(token), scopes, clientName],
  );
  return token;
}

export function bearer(token: string) {
  return { authorization: `Bearer ${token}` };
}

export async function importSampleJson(u: TestUser, overrides: Record<string, unknown> = {}) {
  const a = await testApp();
  const { readFile } = await import('node:fs/promises');
  const raw = await readFile(new URL('../../samples/namuna-reja.json', import.meta.url), 'utf8');
  const doc = { ...JSON.parse(raw), ...overrides };
  const content = JSON.stringify(doc);
  const start = await a.inject({
    method: 'POST', url: '/v1/imports', headers: auth(u),
    payload: { content, mime: 'application/json', sourceLabel: 'test' },
  });
  const importId = start.json().importId as string;
  const act = await a.inject({
    method: 'POST', url: `/v1/imports/${importId}/activate`, headers: auth(u), payload: {},
  });
  if (act.statusCode >= 400) throw new Error(`activate failed: ${act.body}`);
  return { importId, content, ...act.json() as { planId: string; planVersionId: string; goalId: string } };
}

/** Rozilik sahifasini ochib, forma imzosini (`exp`, `sig`) oladi — brauzer qiladigan ish. */
export async function consentForm(base: string, clientId: string, challenge: string, scopes: string[],
  opts: { state?: string; redirectUri?: string; resource?: string } = {}): Promise<URLSearchParams> {
  const redirectUri = opts.redirectUri ?? 'http://127.0.0.1:9999/cb';
  const qs = new URLSearchParams({
    client_id: clientId, redirect_uri: redirectUri, code_challenge: challenge,
    code_challenge_method: 'S256', scope: scopes.join(' '), ...(opts.state ? { state: opts.state } : {}),
    ...(opts.resource ? { resource: opts.resource } : {}),
  });
  const html = await (await fetch(`${base}/oauth/authorize?${qs}`)).text();
  const hidden = (n: string) => new RegExp(`name="${n}" value="([^"]*)"`).exec(html)?.[1] ?? '';
  const form = new URLSearchParams({
    client_id: clientId, redirect_uri: redirectUri, state: opts.state ?? '',
    code_challenge: challenge, resource: hidden('resource'), exp: hidden('exp'), sig: hidden('sig'),
  });
  for (const s of scopes) form.append('scope', s);
  return form;
}

/** Sog'liq va ma'naviy sohalarni AIga ochadi — AI takliflari shu amallarga tegadigan testlar uchun. */
export async function shareAllWithAi(u: TestUser) {
  for (const scope of ['health_records', 'spiritual']) {
    await pool.query(
      `insert into consents (user_id, scope, granted) values ($1,$2,true)
       on conflict (user_id, scope) do update set granted=true`, [u.userId, scope],
    );
  }
}

/** Namuna reja + AIga to'liq ruxsat. */
export async function importShared(u: TestUser, overrides: Record<string, unknown> = {}) {
  await shareAllWithAi(u);
  return importSampleJson(u, overrides);
}
