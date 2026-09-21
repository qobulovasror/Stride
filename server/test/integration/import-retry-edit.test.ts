import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { auth, closeApp, newUser, pool, testApp } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import type { AiProvider } from '../../src/ai/provider.js';
import { extractPlanHeuristic } from '../../src/ai/mock.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

const TEXT = '- Har kuni 07:00 da ertalabki mashq, 20 daqiqa\n\nBu paragraf vazifa emas, lekin foydali izoh bo‘lib qoladi.';

function provider(mode: 'ok' | 'fail'): AiProvider {
  return {
    name: 'test', model: 't-1', isReal: false,
    async complete(req) {
      if (mode === 'fail') throw new Error('provayder vaqtincha ishlamadi');
      const m = req.messages.at(-1)!.content.match(/<matn>\n([\s\S]*?)\n<\/matn>/);
      return {
        json: extractPlanHeuristic(m?.[1] ?? ''),
        usage: { inputTokens: 1, outputTokens: 1 }, provider: 'test', model: 't-1',
      };
    },
  };
}

/** R11 regressiyasi: bir marta yiqilgan importni o'sha matn bilan qayta urinish mumkin bo'lsin. */
describe('yiqilgan importni qayta urinish', () => {
  it('provayder tiklangach ayni matn qayta ishlanadi', async () => {
    const a = await testApp();
    const u = await newUser();

    setAiProvider(provider('fail'));
    const first = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    expect(first.statusCode).toBe(400);
    const failedId = first.json().detail.importId as string;
    const failed = await a.inject({ method: 'GET', url: `/v1/imports/${failedId}`, headers: auth(u) });
    expect(failed.json().status).toBe('failed');
    // Asl matn saqlanib qoladi.
    expect(failed.json().rawText).toContain('ertalabki mashq');

    setAiProvider(provider('ok'));
    const retry = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    expect(retry.statusCode).toBe(201);
    expect(retry.json().status).toBe('review');
    expect(retry.json().extraction.actions.length).toBeGreaterThan(0);

    // Bitta xom hujjat — dublikat yaratilmadi.
    const docs = await pool.query('select count(*)::int as n from raw_documents where user_id=$1', [u.userId]);
    expect(docs.rows[0].n).toBe(1);

    const act = await a.inject({
      method: 'POST', url: `/v1/imports/${retry.json().importId}/activate`, headers: auth(u), payload: {},
    });
    expect(act.statusCode).toBe(200);
    const plans = await a.inject({ method: 'GET', url: '/v1/plans', headers: auth(u) });
    expect(plans.json().plans).toHaveLength(1);
  });

  it('muvaffaqiyatli sessiya qayta ishlanmaydi (dublikat sifatida qaytadi)', async () => {
    const a = await testApp();
    const u = await newUser();
    setAiProvider(provider('ok'));

    const first = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    const again = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    expect(again.json().duplicate).toBe(true);
    expect(again.json().importId).toBe(first.json().importId);
  });
});

/** R12 regressiyasi: faollashtirishdan OLDIN tuzatish mumkin bo'lsin. */
describe('import tekshiruvida tuzatish', () => {
  it('noto‘g‘ri miqdor faollashtirishdan oldin tuzatiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    setAiProvider(provider('ok'));

    const start = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    const key = start.json().extraction.actions[0].stableKey as string;
    expect(start.json().extraction.actions[0].durationMin).toBe(20);

    const act = await a.inject({
      method: 'POST', url: `/v1/imports/${start.json().importId}/activate`, headers: auth(u),
      payload: {
        editedActions: [{
          stableKey: key,
          fields: { title: 'Ertalabki kuch mashqi', durationMin: 25, scheduleRule: { kind: 'weekly', days: [1, 3, 5], time: '07:00' } },
        }],
      },
    });
    expect(act.statusCode).toBe(200);

    const snap = await a.inject({ method: 'GET', url: `/v1/plans/${act.json().planId}`, headers: auth(u) });
    const action = snap.json().snapshot.actions.find((x: { stableKey: string }) => x.stableKey === key);
    expect(action.title).toBe('Ertalabki kuch mashqi');
    expect(action.durationMin).toBe(25);
    expect(action.scheduleRule.days).toEqual([1, 3, 5]);

    // Noto'g'ri qiymat hech bir faol sessiyaga tushmadi.
    const wrong = await pool.query(
      `select count(*)::int as n from scheduled_occurrences where user_id=$1 and duration_min = 20`, [u.userId],
    );
    expect(wrong.rows[0].n).toBe(0);
  });

  it('noma’lum amal kaliti tuzatishda rad etiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    setAiProvider(provider('ok'));
    const start = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    const act = await a.inject({
      method: 'POST', url: `/v1/imports/${start.json().importId}/activate`, headers: auth(u),
      payload: { editedActions: [{ stableKey: 'yoq-amal', fields: { durationMin: 5 } }] },
    });
    expect(act.statusCode).toBe(400);
  });

  it('parchani amalga bog‘lash tanlangan amal ichida topiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    setAiProvider(provider('ok'));
    const start = await a.inject({
      method: 'POST', url: '/v1/imports', headers: auth(u), payload: { content: TEXT, mime: 'text/plain' },
    });
    const key = start.json().extraction.actions[0].stableKey as string;
    const unmapped = start.json().unmapped as Array<{ text: string }>;
    expect(unmapped.length).toBeGreaterThan(0);

    const act = await a.inject({
      method: 'POST', url: `/v1/imports/${start.json().importId}/activate`, headers: auth(u),
      payload: { segmentDecisions: [{ index: 0, decision: 'link_to_action', actionKey: key }] },
    });
    expect(act.statusCode).toBe(200);

    const linked = await a.inject({ method: 'GET', url: `/v1/knowledge?actionKey=${key}`, headers: auth(u) });
    expect(linked.json().cards.length).toBeGreaterThan(0);
  });
});
