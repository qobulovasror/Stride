import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { randomUUID } from 'node:crypto';
import { auth, closeApp, importShared, newUser, pool, PRIVACY_CONSENT, testApp } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import type { AiProvider } from '../../src/ai/provider.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

describe('GDPR 9-modda: aniq rozilik', () => {
  it('rozilik katakchalarisiz hisob ochilmaydi', async () => {
    const a = await testApp();
    const email = `p-${randomUUID()}@example.com`;
    const none = await a.inject({ method: 'POST', url: '/v1/auth/register', payload: { email, password: 'parol12345' } });
    expect(none.statusCode).toBe(400);
    const partial = await a.inject({
      method: 'POST', url: '/v1/auth/register',
      payload: { email, password: 'parol12345', consent: { ...PRIVACY_CONSENT, specialCategoryData: false } },
    });
    expect(partial.statusCode).toBe(400);
  });

  it('rozilik vaqti va versiyasi saqlanadi; eski hisobdan qayta so‘raladi', async () => {
    const a = await testApp();
    const u = await newUser();
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).json().privacyConsentRequired).toBe(false);
    await pool.query('update users set privacy_version=null, special_data_consent_at=null where id=$1', [u.userId]);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).json().privacyConsentRequired).toBe(true);
    const r = await a.inject({ method: 'POST', url: '/v1/me/privacy-consent', headers: auth(u), payload: PRIVACY_CONSENT });
    expect(r.statusCode).toBe(200);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).json().privacyConsentRequired).toBe(false);
  });
});

describe('Chat xavfsizlik qatlami', () => {
  it('og‘riq haqida savolda AI taklifi rejaga tushmaydi va ogohlantirish qaytadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planVersionId } = await importShared(u);
    const p: AiProvider = {
      name: 'fake', model: 'f', isReal: false,
      async complete() {
        return {
          json: {
            reply: 'Og‘irlikni oshiramiz',
            proposal: {
              title: 'Oshirish', summary: 's', assumptions: [], unverifiedClaims: [], scope: 'future_occurrences',
              ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 32 } }],
            },
          },
          usage: { inputTokens: 1, outputTokens: 1 }, provider: 'fake', model: 'f',
        };
      },
    };
    setAiProvider(p);
    const r = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'Tizzam og‘riyapti, mashqni oshiraymi?' } });
    expect(r.statusCode).toBe(200);
    expect(r.json().proposal).toBeNull();
    expect(r.json().safety.flag).toBe('injury');
    const n = await pool.query('select count(*)::int as n from change_proposals where user_id=$1', [u.userId]);
    expect(n.rows[0].n).toBe(0);
    void planVersionId;
  });
});

describe('Rozilik server tomonida majburlanadi', () => {
  it('rozilik yo‘q bo‘lsa qayd yozilmaydi, lekin o‘qish, eksport va o‘chirish ishlaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await pool.query('update users set privacy_version=null, special_data_consent_at=null where id=$1', [u.userId]);
    const w = await a.inject({ method: 'POST', url: '/v1/records/sync', headers: auth(u), payload: {} });
    expect(w.statusCode).toBe(403);
    expect(w.json().error).toBe('privacy_consent_required');
    expect((await a.inject({ method: 'GET', url: '/v1/me/export', headers: auth(u) })).statusCode).toBe(200);
    const ok = await a.inject({ method: 'POST', url: '/v1/me/privacy-consent', headers: auth(u), payload: PRIVACY_CONSENT });
    expect(ok.statusCode).toBe(200);
    expect((await a.inject({ method: 'POST', url: '/v1/records/sync', headers: auth(u), payload: {} })).statusCode).toBe(200);
  });

  it('eski siyosat versiyasiga rozilik qabul qilinmaydi (ilovani yangilash kerak)', async () => {
    const a = await testApp();
    const r = await a.inject({
      method: 'POST', url: '/v1/auth/register',
      payload: { email: `v-${randomUUID()}@example.com`, password: 'parol12345', consent: { ...PRIVACY_CONSENT, privacyVersion: '2020-01-01' } },
    });
    expect(r.statusCode).toBe(409);
    expect(r.json().error).toBe('privacy_outdated');
  });
});

describe('Shoshilinch belgi', () => {
  it('model chaqirilmaydi, kvota sarflanmaydi, aniq yo‘naltirish qaytadi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importShared(u);
    let calls = 0;
    setAiProvider({ name: 'x', model: 'x', isReal: false, async complete() { calls++; return { json: { reply: 'x' }, usage: { inputTokens: 1, outputTokens: 1 }, provider: 'x', model: 'x' }; } });
    const r = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'Yugurganda ko‘kragim og‘riyapti' } });
    expect(r.statusCode).toBe(200);
    expect(r.json().safety.flag).toBe('urgent');
    expect(r.json().reply).toContain('103');
    expect(calls).toBe(0);
    const q = await pool.query('select coalesce(sum(request_count),0)::int as n from ai_usage where user_id=$1', [u.userId]);
    expect(q.rows[0].n).toBe(0);
  });
});
