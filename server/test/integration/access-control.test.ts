import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createHash, randomBytes } from 'node:crypto';
import { auth, closeApp, consentForm, importShared, newUser, pool, testApp, type TestUser } from '../helpers.js';
import { createProposal } from '../../src/domain/proposal-service.js';

let base: string;
beforeAll(async () => {
  const app = await testApp();
  await app.listen({ port: 0, host: '127.0.0.1' });
  const addr = app.server.address();
  base = `http://127.0.0.1:${typeof addr === 'object' && addr ? addr.port : 0}`;
});
afterAll(async () => { await closeApp(); await pool.end(); });

/** API1 (BOLA): boshqa foydalanuvchining obyektiga ID bilan kirib bo'lmaydi. */
describe('obyekt darajasidagi ruxsat (OWASP API1)', () => {
  let owner: TestUser, intruder: TestUser;
  let ids: { planId: string; planVersionId: string; importId: string; proposalId: string; originId: string };

  beforeAll(async () => {
    owner = await newUser();
    intruder = await newUser();
    const imp = await importShared(owner);
    const prop = await createProposal(pool, { userId: owner.userId, timezone: 'Asia/Tashkent', origin: 'ai_chat' }, {
      planId: imp.planId, baseVersionId: imp.planVersionId, title: 't', summary: 's',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences', unverifiedClaims: [],
      ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { title: 'Yurish' } }],
    });
    const origin = (await pool.query('select id from origins where user_id=$1 limit 1', [owner.userId])).rows[0].id;
    ids = { planId: imp.planId, planVersionId: imp.planVersionId, importId: imp.importId, proposalId: prop.id, originId: origin };
  });

  it.each([
    ['GET', () => `/v1/plans/${ids.planId}`],
    ['GET', () => `/v1/plans/${ids.planId}/versions`],
    ['GET', () => `/v1/imports/${ids.importId}`],
    ['GET', () => `/v1/origins/${ids.originId}`],
    ['GET', () => `/v1/proposals/${ids.proposalId}`],
  ])('%s %s begona foydalanuvchiga 404', async (method, url) => {
    const a = await testApp();
    const r = await a.inject({ method: method as 'GET', url: url(), headers: auth(intruder) });
    expect(r.statusCode).toBe(404);
  });

  it('begona taklifni qabul qilib, rejani tahrirlab va importni faollashtirib bo‘lmaydi', async () => {
    const a = await testApp();
    const decide = await a.inject({ method: 'POST', url: `/v1/proposals/${ids.proposalId}/decide`, headers: auth(intruder), payload: { decision: 'accept' } });
    expect(decide.statusCode).toBe(404);
    const edit = await a.inject({
      method: 'POST', url: `/v1/plans/${ids.planId}/edit`, headers: auth(intruder),
      payload: { reason: 'x', ops: [{ op: 'remove_action', stableKey: 'tez-yurish' }] },
    });
    expect(edit.statusCode).toBe(404);
    const act = await a.inject({ method: 'POST', url: `/v1/imports/${ids.importId}/activate`, headers: auth(intruder), payload: {} });
    expect(act.statusCode).toBe(404);
    const status = await pool.query('select status from change_proposals where id=$1', [ids.proposalId]);
    expect(status.rows[0].status).toBe('pending');
  });

  it('ro‘yxatlar faqat o‘z ma’lumotini qaytaradi', async () => {
    const a = await testApp();
    for (const url of ['/v1/plans', '/v1/proposals', '/v1/imports']) {
      const body = JSON.stringify((await a.inject({ method: 'GET', url, headers: auth(intruder) })).json());
      expect(body).not.toContain(ids.planId);
    }
  });
});

describe('OAuth kodi (RFC 9700 §4.5)', () => {
  async function code(u: TestUser) {
    const reg = await fetch(`${base}/oauth/register`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ client_name: 'c', redirect_uris: ['http://127.0.0.1:9999/cb'] }),
    });
    const { client_id } = await reg.json() as { client_id: string };
    const verifier = randomBytes(40).toString('base64url');
    const form = await consentForm(base, client_id, createHash('sha256').update(verifier).digest('base64url'), ['plan:read']);
    form.set('email', u.email); form.set('password', 'parol12345'); form.set('decision', 'allow');
    const d = await fetch(`${base}/oauth/authorize/decision`, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: form, redirect: 'manual' });
    return { client_id, verifier, code: new URL(d.headers.get('location')!).searchParams.get('code')! };
  }
  const exchange = (c: { client_id: string; verifier: string; code: string }) => fetch(`${base}/oauth/token`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ grant_type: 'authorization_code', code: c.code, redirect_uri: 'http://127.0.0.1:9999/cb', client_id: c.client_id, code_verifier: c.verifier }),
  });

  it('kod bir marta ishlaydi', async () => {
    const c = await code(await newUser());
    expect((await exchange(c)).status).toBe(200);
    expect((await exchange(c)).status).toBe(400);
  });

  it('muddati o‘tgan kod qabul qilinmaydi', async () => {
    const c = await code(await newUser());
    await pool.query(`update oauth_codes set expires_at = now() - interval '1 second' where client_id=$1`, [c.client_id]);
    expect((await exchange(c)).status).toBe(400);
  });

  it('boshqa (ro‘yxatdagi) mijoz nomidan almashtirib bo‘lmaydi', async () => {
    const c = await code(await newUser());
    const other = await code(await newUser());
    expect((await exchange({ ...c, client_id: other.client_id })).status).toBe(400);
  });
});

describe('Eksport va o‘chirish (GDPR 15/17)', () => {
  it('eksport barcha asosiy bo‘limlarni o‘z ma’lumoti bilan qaytaradi, parol hashisiz', async () => {
    const a = await testApp();
    const u = await newUser();
    await importShared(u);
    const other = await newUser();
    await importShared(other);
    const r = await a.inject({ method: 'GET', url: '/v1/me/export', headers: auth(u) });
    const body = r.json();
    for (const k of ['user', 'plans', 'actions', 'occurrences', 'completions', 'profileFacts', 'rawDocuments']) {
      expect(body).toHaveProperty(k);
    }
    expect(body.plans.length).toBeGreaterThan(0);
    const text = JSON.stringify(body);
    expect(text).not.toContain('password_hash');
    expect(text).not.toContain(other.userId);
  });

  it('o‘chirish barcha ma’lumotni olib tashlaydi va tokenni bekor qiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importShared(u);
    const r = await a.inject({ method: 'DELETE', url: '/v1/me', headers: auth(u), payload: { confirm: 'DELETE' } });
    expect(r.statusCode).toBe(200);
    for (const t of ['plans', 'scheduled_occurrences', 'raw_documents', 'profile_facts', 'access_grants']) {
      const n = await pool.query(`select count(*)::int as n from ${t} where user_id=$1`, [u.userId]);
      expect(n.rows[0].n, t).toBe(0);
    }
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).statusCode).toBe(401);
  });
});
