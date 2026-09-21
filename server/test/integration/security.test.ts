import { afterAll, describe, expect, it } from 'vitest';
import { auth, bearer, closeApp, importSampleJson, mcpToken, newUser, pool, testApp } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

/**
 * R1 regressiyasi: MCP tokeni mobil REST yuzasida foydalanuvchi huquqini olmasligi kerak.
 * MCP yuzasi faqat `/mcp`; `/v1/*` hisob egasining ilovasi uchun.
 */
describe('MCP tokeni /v1 yuzasiga kira olmaydi', () => {
  it('ulashish ruxsatini o‘zgartira olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const token = await mcpToken(u, ['plan:read']);

    const res = await a.inject({
      method: 'PUT', url: '/v1/consents', headers: bearer(token),
      payload: { scope: 'spiritual', granted: true },
    });
    expect(res.statusCode).toBe(403);

    const after = await a.inject({ method: 'GET', url: '/v1/consents', headers: auth(u) });
    const spiritual = (after.json().consents as Array<{ scope: string; granted: boolean }>)
      .find((c) => c.scope === 'spiritual');
    expect(spiritual!.granted).toBe(false);
  });

  it('taklifni foydalanuvchi o‘rniga qabul qila olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importSampleJson(u);
    const { createProposal } = await import('../../src/domain/proposal-service.js');
    const prop = await createProposal(pool, { userId: u.userId, timezone: 'Asia/Tashkent', origin: 'mcp' }, {
      planId, baseVersionId: planVersionId, title: 'T', summary: 'T',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences',
      ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 45 } }],
      unverifiedClaims: [],
    });

    const token = await mcpToken(u, ['plan:read', 'proposal:write']);
    const res = await a.inject({
      method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: bearer(token),
      payload: { decision: 'accept' },
    });
    expect(res.statusCode).toBe(403);

    const plan = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(plan.json().plan.current_version_id).toBe(planVersionId);
  });

  it('rejani to‘g‘ridan-to‘g‘ri tahrirlay olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    const token = await mcpToken(u, ['plan:read', 'proposal:write']);
    const res = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: bearer(token),
      payload: { reason: 'x', ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 5 } }] },
    });
    expect(res.statusCode).toBe(403);
  });

  it('eksport va hisobni o‘chirish yo‘llariga kira olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const token = await mcpToken(u, ['plan:read', 'progress:read', 'sources:read', 'proposal:write', 'record:write']);

    expect((await a.inject({ method: 'GET', url: '/v1/me/export', headers: bearer(token) })).statusCode).toBe(403);
    expect((await a.inject({ method: 'DELETE', url: '/v1/me', headers: bearer(token), payload: { confirm: 'DELETE' } })).statusCode).toBe(403);
    expect((await a.inject({ method: 'DELETE', url: `/v1/connections/${'00000000-0000-0000-0000-000000000000'}`, headers: bearer(token) })).statusCode).toBe(403);

    // Hisob hali joyida.
    const me = await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) });
    expect(me.statusCode).toBe(200);
  });

  it('qayd yozish va o‘qish yo‘llariga ham kira olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const token = await mcpToken(u, ['record:write', 'progress:read']);
    expect((await a.inject({ method: 'GET', url: '/v1/today', headers: bearer(token) })).statusCode).toBe(403);
    expect((await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: bearer(token),
      payload: { completions: [] },
    })).statusCode).toBe(403);
  });

  it('mobil token odatdagidek ishlaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    expect((await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) })).statusCode).toBe(200);
    expect((await a.inject({
      method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'spiritual', granted: true },
    })).statusCode).toBe(200);
  });
});
