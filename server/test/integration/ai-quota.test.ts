import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import type { AiProvider } from '../../src/ai/provider.js';
import { config } from '../../src/lib/config.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

function countingProvider() {
  let calls = 0;
  const p: AiProvider = {
    name: 'counter', model: 'c-1', isReal: false,
    async complete(req) {
      calls += 1;
      return {
        json: req.jsonSchema?.name === 'plan_extraction'
          ? { actions: [], knowledge: [], sources: [] }
          : req.jsonSchema?.name === 'weekly_review'
            ? { narrative: 'ok' }
            : { reply: 'ok' },
        usage: { inputTokens: 10, outputTokens: 5 }, provider: 'counter', model: 'c-1',
      };
    },
  };
  setAiProvider(p);
  return { calls: () => calls };
}

async function fillQuota(userId: string, n: number) {
  const today = new Date().toISOString().slice(0, 10);
  await pool.query(
    `insert into ai_usage (user_id, on_date, kind, request_count) values ($1,$2,'chat',$3)
     on conflict (user_id, on_date, kind) do update set request_count = excluded.request_count`,
    [userId, today, n],
  );
}

/** R10 regressiyasi: limit tugagach pullik provayderga umuman chiqilmasligi kerak. */
describe('AI kunlik chegarasi', () => {
  it('limit tugagach chat provayderni chaqirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    await fillQuota(u.userId, config.ai.dailyRequestLimit);

    const c = countingProvider();
    const res = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(res.statusCode).toBe(409);
    expect(c.calls()).toBe(0);
  });

  it('limit tugagach haftalik sharh ham chaqirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    await fillQuota(u.userId, config.ai.dailyRequestLimit);

    const c = countingProvider();
    const res = await a.inject({ method: 'POST', url: '/v1/ai/review', headers: auth(u), payload: { planId } });
    expect(res.statusCode).toBe(200); // statistika baribir qaytadi
    expect(res.json().aiAvailable).toBe(false);
    expect(c.calls()).toBe(0);
  });

  it('import ham hisobga kiradi va limitdan keyin chaqirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const c = countingProvider();

    const first = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u),
      payload: { content: '- Har kuni 07:00 da mashq, 20 daqiqa', mime: 'text/plain' },
    });
    expect(first.statusCode).toBe(201);
    expect(c.calls()).toBe(1);

    const usage = await pool.query(
      `select sum(request_count)::int as n from ai_usage where user_id=$1 and on_date=current_date`, [u.userId],
    );
    expect(usage.rows[0].n).toBeGreaterThanOrEqual(1);

    await fillQuota(u.userId, config.ai.dailyRequestLimit);
    const second = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u),
      payload: { content: '- Har kuni 08:00 da yurish, 30 daqiqa', mime: 'text/plain' },
    });
    expect(second.statusCode).toBeGreaterThanOrEqual(400);
    expect(c.calls()).toBe(1);
  });

  it('parallel so‘rovlarda limit oshib ketmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    await fillQuota(u.userId, config.ai.dailyRequestLimit - 2);

    const c = countingProvider();
    const results = await Promise.all(
      Array.from({ length: 6 }, () =>
        a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } })),
    );
    const ok = results.filter((r) => r.statusCode === 200).length;
    expect(ok).toBe(2);
    expect(c.calls()).toBe(2);

    const usage = await pool.query(
      `select sum(request_count)::int as n from ai_usage where user_id=$1 and on_date=current_date`, [u.userId],
    );
    expect(usage.rows[0].n).toBe(config.ai.dailyRequestLimit);
  });

  it('provayder xato bersa rezervatsiya qaytariladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);

    const before = await pool.query(
      `select coalesce(sum(request_count),0)::int as n from ai_usage where user_id=$1 and on_date=current_date`, [u.userId],
    );
    setAiProvider({
      name: 'broken', model: 'b', isReal: false,
      async complete() { throw new Error('tarmoq xatosi'); },
    });
    const res = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(res.statusCode).toBe(503);

    const after = await pool.query(
      `select coalesce(sum(request_count),0)::int as n from ai_usage where user_id=$1 and on_date=current_date`, [u.userId],
    );
    expect(after.rows[0].n).toBe(before.rows[0].n);
  });
});
