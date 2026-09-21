import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createHash, randomBytes } from 'node:crypto';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import type { TestUser } from '../helpers.js';

let base: string;

beforeAll(async () => {
  const app = await testApp();
  await app.listen({ port: 0, host: '127.0.0.1' });
  const addr = app.server.address();
  base = `http://127.0.0.1:${typeof addr === 'object' && addr ? addr.port : 0}`;
  process.env.PUBLIC_URL = base;
});
afterAll(async () => { await closeApp(); await pool.end(); });

/** Haqiqiy OAuth 2.1 + PKCE oqimi: ro'yxat -> rozilik -> kod -> token. */
async function connectOAuth(u: TestUser, scopes: string[], password = 'parol12345') {
  const reg = await fetch(`${base}/oauth/register`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ client_name: 'Test AI mijozi', redirect_uris: ['http://127.0.0.1:9999/cb'] }),
  });
  const { client_id } = await reg.json() as { client_id: string };

  const verifier = randomBytes(40).toString('base64url');
  const challenge = createHash('sha256').update(verifier).digest('base64url');

  const page = await fetch(`${base}/oauth/authorize?client_id=${client_id}&redirect_uri=${encodeURIComponent('http://127.0.0.1:9999/cb')}&code_challenge=${challenge}&code_challenge_method=S256&scope=${encodeURIComponent(scopes.join(' '))}&state=xyz`);
  expect(page.status).toBe(200);
  expect(await page.text()).toContain('Ruxsat berish');

  const form = new URLSearchParams();
  form.set('client_id', client_id);
  form.set('redirect_uri', 'http://127.0.0.1:9999/cb');
  form.set('state', 'xyz');
  form.set('code_challenge', challenge);
  form.set('email', u.email);
  form.set('password', password);
  form.set('decision', 'allow');
  for (const s of scopes) form.append('scope', s);

  const decision = await fetch(`${base}/oauth/authorize/decision`, {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: form, redirect: 'manual',
  });
  expect(decision.status).toBe(302);
  const location = new URL(decision.headers.get('location')!);
  expect(location.searchParams.get('state')).toBe('xyz');
  const code = location.searchParams.get('code')!;

  const tok = await fetch(`${base}/oauth/token`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      grant_type: 'authorization_code', code, redirect_uri: 'http://127.0.0.1:9999/cb',
      client_id, code_verifier: verifier,
    }),
  });
  expect(tok.status).toBe(200);
  return { ...(await tok.json() as { access_token: string }), client_id, verifier, code };
}

async function mcpClient(token: string) {
  const client = new Client({ name: 'test-client', version: '1.0.0' });
  const transport = new StreamableHTTPClientTransport(new URL(`${base}/mcp`), {
    requestInit: { headers: { authorization: `Bearer ${token}` } },
  });
  await client.connect(transport);
  return client;
}

function payload(res: unknown) {
  const r = res as { content: Array<{ type: string; text: string }>; isError?: boolean };
  return { isError: !!r.isError, data: JSON.parse(r.content[0]!.text) };
}

describe('MCP serveri', () => {
  it('discovery hujjatlari mavjud', async () => {
    const pr = await (await fetch(`${base}/.well-known/oauth-protected-resource`)).json() as { scopes_supported: string[] };
    expect(pr.scopes_supported).toContain('proposal:write');
    const as = await (await fetch(`${base}/.well-known/oauth-authorization-server`)).json() as { code_challenge_methods_supported: string[] };
    expect(as.code_challenge_methods_supported).toEqual(['S256']);
  });

  it('tokensiz so‘rov 401 va WWW-Authenticate qaytaradi', async () => {
    const r = await fetch(`${base}/mcp`, {
      method: 'POST', headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' }),
    });
    expect(r.status).toBe(401);
    expect(r.headers.get('www-authenticate')).toContain('resource_metadata');
  });

  it('PKCE verifier noto‘g‘ri bo‘lsa token berilmaydi', async () => {
    const u = await newUser();
    const reg = await fetch(`${base}/oauth/register`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ client_name: 'Bad', redirect_uris: ['http://127.0.0.1:9999/cb'] }),
    });
    const { client_id } = await reg.json() as { client_id: string };
    const verifier = randomBytes(40).toString('base64url');
    const challenge = createHash('sha256').update(verifier).digest('base64url');
    const form = new URLSearchParams({
      client_id, redirect_uri: 'http://127.0.0.1:9999/cb', code_challenge: challenge,
      email: u.email, password: 'parol12345', decision: 'allow',
    });
    form.append('scope', 'plan:read');
    const d = await fetch(`${base}/oauth/authorize/decision`, {
      method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: form, redirect: 'manual',
    });
    const code = new URL(d.headers.get('location')!).searchParams.get('code')!;
    const bad = await fetch(`${base}/oauth/token`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ grant_type: 'authorization_code', code, redirect_uri: 'http://127.0.0.1:9999/cb', client_id, code_verifier: randomBytes(40).toString('base64url') }),
    });
    expect(bad.status).toBe(400);
  });

  it('vositalar ro‘yxati va reja o‘qish ishlaydi', async () => {
    const u = await newUser();
    await importSampleJson(u);
    const { access_token } = await connectOAuth(u, ['plan:read', 'progress:read', 'sources:read', 'proposal:write']);
    const client = await mcpClient(access_token);

    const tools = await client.listTools();
    expect(tools.tools.map((t) => t.name).sort())
      .toEqual(['get_action_sources', 'get_plan', 'get_progress_summary', 'propose_plan_import', 'propose_plan_patch']);

    const plan = payload(await client.callTool({ name: 'get_plan', arguments: {} }));
    expect(plan.isError).toBe(false);
    expect(plan.data.snapshot.actions).toHaveLength(5);
    expect(plan.data.sync.note).toMatch(/lokal bazani/);

    const progress = payload(await client.callTool({ name: 'get_progress_summary', arguments: {} }));
    expect(progress.data.summary.counts).toHaveProperty('no_record');

    const sources = payload(await client.callTool({
      name: 'get_action_sources', arguments: { actionStableKey: 'ertalabki-kuch-mashqi' },
    }));
    expect(sources.data.origin.kind).toBe('import');
    expect(sources.data.origin.excerpt).toContain('strideImportVersion');
    await client.close();
  });

  it('ruxsat yetmasa vosita rad etadi', async () => {
    const u = await newUser();
    await importSampleJson(u);
    const { access_token } = await connectOAuth(u, ['plan:read']);
    const client = await mcpClient(access_token);
    const res = payload(await client.callTool({ name: 'get_progress_summary', arguments: {} }));
    expect(res.isError).toBe(true);
    expect(res.data.error).toMatch(/progress:read/);
    await client.close();
  });

  it('boshqa foydalanuvchining planId si bilan ma’lumot berilmaydi', async () => {
    const victim = await newUser();
    const attacker = await newUser();
    const { planId } = await importSampleJson(victim);
    const { access_token } = await connectOAuth(attacker, ['plan:read']);
    const client = await mcpClient(access_token);
    const res = payload(await client.callTool({ name: 'get_plan', arguments: { planId } }));
    expect(res.isError).toBe(true);
    expect(res.data.error).toMatch(/topilmadi/);
    await client.close();
  });

  it('MCP taklifi rejani darhol o‘zgartirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importSampleJson(u);
    const { access_token } = await connectOAuth(u, ['plan:read', 'proposal:write']);
    const client = await mcpClient(access_token);

    const res = payload(await client.callTool({
      name: 'propose_plan_patch',
      arguments: {
        baseVersionId: planVersionId, title: 'Yurishni uzaytirish',
        summary: 'Tez yurishni 40 daqiqaga oshirish', rationale: 'Ikki hafta to‘liq bajarilgan',
        assumptions: ['Vaqt bor'], scope: 'future_occurrences',
        ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 40 } }],
      },
    }));
    expect(res.isError).toBe(false);
    expect(res.data.status).toBe('pending');

    const plan = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(plan.json().plan.current_version_id).toBe(planVersionId);
    expect(plan.json().snapshot.actions.find((x: { stableKey: string }) => x.stableKey === 'tez-yurish').durationMin).toBe(30);

    // Foydalanuvchi ilovada tasdiqlaydi.
    const decided = await a.inject({
      method: 'POST', url: `/v1/proposals/${res.data.proposalId}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(decided.json().status).toBe('accepted');
    const after = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(after.json().snapshot.actions.find((x: { stableKey: string }) => x.stableKey === 'tez-yurish').durationMin).toBe(40);
    await client.close();
  });

  it('domen qoidasini buzgan ops qabul qilinmaydi', async () => {
    const u = await newUser();
    const { planVersionId } = await importSampleJson(u);
    const { access_token } = await connectOAuth(u, ['plan:read', 'proposal:write']);
    const client = await mcpClient(access_token);

    const bad = payload(await client.callTool({
      name: 'propose_plan_patch',
      arguments: {
        baseVersionId: planVersionId, title: 'Yaroqsiz', summary: 'x',
        ops: [{ op: 'delete_everything', stableKey: 'tez-yurish' }],
      },
    }));
    expect(bad.isError).toBe(true);

    // Ma'naviy amal yuklamasini AI oshira olmaydi.
    const spiritual = payload(await client.callTool({
      name: 'propose_plan_patch',
      arguments: {
        baseVersionId: planVersionId, title: 'Namozni oshirish', summary: 'x',
        ops: [{ op: 'update_action', stableKey: 'bomdod-namozi', fields: { durationMin: 60 } }],
      },
    }));
    expect(spiritual.isError).toBe(true);
    expect(spiritual.data.error).toMatch(/Ma’naviy/);
    await client.close();
  });

  it('ulanishni bekor qilish tokenni darhol ishlamas qiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const { access_token } = await connectOAuth(u, ['plan:read']);
    const client = await mcpClient(access_token);
    expect(payload(await client.callTool({ name: 'get_plan', arguments: {} })).isError).toBe(false);
    await client.close();

    const conns = await a.inject({ method: 'GET', url: '/v1/connections', headers: auth(u) });
    expect(conns.json().connections).toHaveLength(1);
    await a.inject({ method: 'DELETE', url: `/v1/connections/${conns.json().connections[0].id}`, headers: auth(u) });

    const r = await fetch(`${base}/mcp`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: `Bearer ${access_token}` },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' }),
    });
    expect(r.status).toBe(401);
  });
});
