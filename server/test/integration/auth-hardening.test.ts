import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createHash, randomBytes } from 'node:crypto';
import { auth, closeApp, consentForm, mcpToken, newUser, pool, PRIVACY_CONSENT, testApp } from '../helpers.js';
import { buildApp } from '../../src/app.js';
import { config } from '../../src/lib/config.js';

let base: string;

beforeAll(async () => {
  const app = await testApp();
  await app.listen({ port: 0, host: '127.0.0.1' });
  const addr = app.server.address();
  base = `http://127.0.0.1:${typeof addr === 'object' && addr ? addr.port : 0}`;
});
afterAll(async () => { await closeApp(); await pool.end(); });

async function registerClient(redirect = 'http://127.0.0.1:9999/cb') {
  const r = await fetch(`${base}/oauth/register`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ client_name: 'Hardening', redirect_uris: [redirect] }),
  });
  return { status: r.status, clientId: (await r.json() as { client_id: string }).client_id };
}

function challenge() {
  return createHash('sha256').update(randomBytes(40).toString('base64url')).digest('base64url');
}

async function decide(form: URLSearchParams) {
  return fetch(`${base}/oauth/authorize/decision`, {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: form, redirect: 'manual',
  });
}

describe('OAuth rozilik: open redirect va forma yaxlitligi', () => {
  it('forma imzosiz yuborilsa yo‘naltirmaydi (deny ham)', async () => {
    const { clientId } = await registerClient();
    const form = new URLSearchParams({
      client_id: clientId, redirect_uri: 'https://evil.example/steal', code_challenge: challenge(),
      exp: String(Date.now() + 60_000), sig: 'x', decision: 'deny',
    });
    const r = await decide(form);
    expect(r.status).toBe(400);
    expect(r.headers.get('location')).toBeNull();
  });

  it('imzolangan formadagi redirect_uri almashtirilsa rad etiladi', async () => {
    const u = await newUser();
    const { clientId } = await registerClient();
    const form = await consentForm(base, clientId, challenge(), ['plan:read']);
    form.set('redirect_uri', 'https://evil.example/steal');
    form.set('email', u.email); form.set('password', 'parol12345'); form.set('decision', 'allow');
    const r = await decide(form);
    expect(r.status).toBe(400);
    expect(r.headers.get('location')).toBeNull();
  });

  it('ro‘yxatda yo‘q mijoz uchun deny ham tashqariga yo‘naltirmaydi', async () => {
    const form = await consentForm(base, 'cli_missing', challenge(), ['plan:read']);
    form.set('decision', 'deny');
    const r = await decide(form);
    expect(r.status).toBe(400);
  });

  it('to‘g‘ri deny ro‘yxatdagi manzilga access_denied bilan qaytadi', async () => {
    const { clientId } = await registerClient();
    const form = await consentForm(base, clientId, challenge(), ['plan:read'], { state: 's1' });
    form.set('decision', 'deny');
    const r = await decide(form);
    expect(r.status).toBe(302);
    const loc = new URL(r.headers.get('location')!);
    expect(loc.origin + loc.pathname).toBe('http://127.0.0.1:9999/cb');
    expect(loc.searchParams.get('error')).toBe('access_denied');
  });

  it('rozilik sahifasini ramkaga qo‘yib bo‘lmaydi va qaytish manzili ko‘rinadi', async () => {
    const { clientId } = await registerClient();
    const qs = new URLSearchParams({
      client_id: clientId, redirect_uri: 'http://127.0.0.1:9999/cb', code_challenge: challenge(),
      code_challenge_method: 'S256', scope: 'plan:read',
    });
    const r = await fetch(`${base}/oauth/authorize?${qs}`);
    expect(r.headers.get('x-frame-options')).toBe('DENY');
    expect(r.headers.get('content-security-policy')).toContain("frame-ancestors 'none'");
    expect(await r.text()).toContain('127.0.0.1:9999');
  });

  it('xavfli redirect_uri bilan mijoz ro‘yxatdan o‘tmaydi', async () => {
    expect((await registerClient('javascript:alert(1)')).status).toBe(400);
    expect((await registerClient('http://evil.example/cb')).status).toBe(400);
    expect((await registerClient('https://ok.example/cb#frag')).status).toBe(400);
    expect((await registerClient('https://ok.example/cb')).status).toBe(201);
    expect((await registerClient('com.example.app:/oauth')).status).toBe(201);
  });
});

describe('Kirish: lockout, timezone, parol', () => {
  it('10 ta xato urinishdan keyin to‘g‘ri parol ham vaqtincha qabul qilinmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    for (let i = 0; i < 10; i++) {
      const r = await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'xato-parol-1' } });
      expect(r.statusCode).toBe(403);
    }
    const ok = await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'parol12345' } });
    expect(ok.statusCode).toBe(429);
    expect(ok.json().error).toBe('account_locked');
    await pool.query('update users set locked_until = now() - interval \'1 second\' where id=$1', [u.userId]);
    // Qulf tugagach bitta xato hisobni qayta qulflamaydi.
    const oneBad = await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'xato-parol-1' } });
    expect(oneBad.statusCode).toBe(403);
    const after = await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'parol12345' } });
    expect(after.statusCode).toBe(200);
  });

  it('parallel urinishlar chegaradan ortiq parol tekshira olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const burst = await Promise.all(Array.from({ length: 15 }, () =>
      a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'xato-parol-1' } })));
    const codes = burst.map((r) => r.statusCode);
    expect(codes.filter((c) => c === 403).length).toBeLessThanOrEqual(10);
    expect(codes.filter((c) => c === 429).length).toBeGreaterThanOrEqual(5);
  });

  it('noto‘g‘ri vaqt mintaqasi qabul qilinmaydi', async () => {
    const a = await testApp();
    const r = await a.inject({ method: 'POST', url: '/v1/auth/register', payload: { email: `tz-${randomBytes(4).toString('hex')}@example.com`, password: 'parol12345', timezone: 'Mars/Olympus', consent: PRIVACY_CONSENT } });
    expect(r.statusCode).toBe(400);
    const u = await newUser();
    const p = await a.inject({ method: 'PATCH', url: '/v1/me', headers: auth(u), payload: { timezone: 'Not/AZone' } });
    expect(p.statusCode).toBe(400);
    const ok = await a.inject({ method: 'PATCH', url: '/v1/me', headers: auth(u), payload: { timezone: 'Europe/Berlin' } });
    expect(ok.statusCode).toBe(200);
  });

  it('eski formatdagi parol hashi bilan kirish ishlaydi va hash yangilanadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { scryptSync } = await import('node:crypto');
    const salt = randomBytes(16);
    const legacy = `scrypt$${salt.toString('base64url')}$${scryptSync('eski-parol-1', salt, 64).toString('base64url')}`;
    await pool.query('update users set password_hash=$2 where id=$1', [u.userId, legacy]);
    const r = await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'eski-parol-1' } });
    expect(r.statusCode).toBe(200);
    const h = (await pool.query('select password_hash from users where id=$1', [u.userId])).rows[0].password_hash;
    expect(h).toMatch(/^scrypt\$ln=15,r=8,p=3\$/);
  });

  it('parol almashtirish joriy parolni talab qiladi va boshqa sessiyalarni yopadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const other = (await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'parol12345' } })).json().token;
    await mcpToken(u, ['plan:read']);
    const bad = await a.inject({ method: 'POST', url: '/v1/auth/password', headers: auth(u), payload: { currentPassword: 'xato', newPassword: 'yangi-parol-1' } });
    expect(bad.statusCode).toBe(400);
    expect(bad.json().error).toBe('invalid_credentials');
    const ok = await a.inject({ method: 'POST', url: '/v1/auth/password', headers: auth(u), payload: { currentPassword: 'parol12345', newPassword: 'yangi-parol-1' } });
    expect(ok.statusCode).toBe(200);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).statusCode).toBe(200);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: { authorization: `Bearer ${other}` } })).statusCode).toBe(401);
    const grant = await pool.query(`select revoked_at from access_grants where user_id=$1 and kind='mcp'`, [u.userId]);
    expect(grant.rows[0].revoked_at).not.toBeNull();
    const login = await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'yangi-parol-1' } });
    expect(login.statusCode).toBe(200);
  });

  it('logout-others joriy sessiyani qoldiradi', async () => {
    const a = await testApp();
    const u = await newUser();
    const other = (await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'parol12345' } })).json().token;
    const r = await a.inject({ method: 'POST', url: '/v1/auth/logout-others', headers: auth(u) });
    expect(r.json().revoked).toBe(1);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).statusCode).toBe(200);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: { authorization: `Bearer ${other}` } })).statusCode).toBe(401);
  });

  it('mobil token muddatli', async () => {
    const u = await newUser();
    const r = await pool.query(`select expires_at > now() + interval '59 days' as ok from access_grants where user_id=$1 and kind='mobile'`, [u.userId]);
    expect(r.rows[0].ok).toBe(true);
  });
});

describe('Chegara va sarlavhalar', () => {
  it('X-Forwarded-For almashtirilsa ham kirish limiti ishlaydi', async () => {
    const prev = config.authRateLimit;
    (config as { authRateLimit: number }).authRateLimit = 3;
    const app = await buildApp();
    await app.ready();
    try {
      const codes: number[] = [];
      for (let i = 0; i < 5; i++) {
        const r = await app.inject({
          method: 'POST', url: '/v1/auth/login', headers: { 'x-forwarded-for': `10.0.0.${i}` },
          payload: { email: 'nobody@example.com', password: 'parol12345' },
        });
        codes.push(r.statusCode);
      }
      expect(codes.slice(0, 3)).toEqual([403, 403, 403]);
      expect(codes.slice(3)).toEqual([429, 429]);
    } finally {
      (config as { authRateLimit: number }).authRateLimit = prev;
      await app.close();
    }
  });

  it('/health muhit va model nomini oshkor qilmaydi; xavfsizlik sarlavhalari bor', async () => {
    const a = await testApp();
    const r = await a.inject({ method: 'GET', url: '/health' });
    expect(r.json()).toEqual({ ok: true, ai: { available: expect.any(Boolean) } });
    expect(r.headers['x-content-type-options']).toBe('nosniff');
    expect(r.headers['access-control-allow-origin']).toBeUndefined();
  });
});

describe('Operatsion (P3)', () => {
  it('/health/ready DB ni tekshiradi', async () => {
    const a = await testApp();
    const r = await a.inject({ method: 'GET', url: '/health/ready' });
    expect(r.json()).toEqual({ ok: true, db: true });
  });

  it('hisob o‘chirilganda audit izi saqlanadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const r = await a.inject({ method: 'DELETE', url: '/v1/me', headers: auth(u), payload: { confirm: 'DELETE' } });
    expect(r.statusCode).toBe(200);
    const log = await pool.query(`select user_id from audit_log where action='account.delete' and entity_id=$1`, [u.userId]);
    expect(log.rows).toHaveLength(1);
    expect(log.rows[0].user_id).toBeNull();
  });

  it('sessiyalar oralig‘i cheklangan', async () => {
    const a = await testApp();
    const u = await newUser();
    const big = await a.inject({ method: 'GET', url: '/v1/occurrences?from=2020-01-01&to=2026-01-01', headers: auth(u) });
    expect(big.statusCode).toBe(400);
    const back = await a.inject({ method: 'GET', url: '/v1/occurrences?from=2026-02-01&to=2026-01-01', headers: auth(u) });
    expect(back.statusCode).toBe(400);
  });
});

describe('Sinxron tortish kursori', () => {
  it('kesilmagan javobda nextSince yo‘q, eski since ham qabul qilinadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const r = await a.inject({ method: 'GET', url: '/v1/sync/pull?since=2000-01-01T00:00:00.000Z', headers: auth(u) });
    expect(r.statusCode).toBe(200);
    expect(r.json().truncated).toBe(false);
    expect(r.json().nextSince).toBeNull();
  });
});
