import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importShared, newUser, pool, testApp } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

async function originOf(u: Awaited<ReturnType<typeof newUser>>, planId: string, key: string) {
  const r = await pool.query(
    `select a.origin_id from action_definitions a
       join plans pl on pl.current_version_id = a.plan_version_id
      where pl.id = $1 and a.user_id = $2 and a.stable_key = $3`,
    [planId, u.userId, key],
  );
  return r.rows[0]?.origin_id as string | null | undefined;
}

/** R7 regressiyasi: kelib chiqish reja tahriridan keyin ham saqlanishi kerak. */
describe('amal kelib chiqishi versiyalar orasida saqlanadi', () => {
  it('bitta maydon tahriridan keyin ham manba ochiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importShared(u);

    const before = await originOf(u, planId, 'tez-yurish');
    expect(before).toBeTruthy();

    const edit = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'davomiylik', ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 35 } }] },
    });
    expect(edit.statusCode).toBe(200);

    const after = await originOf(u, planId, 'tez-yurish');
    expect(after).toBe(before);

    // Manba sahifasi asl matn parchasini beradi.
    const origin = await a.inject({ method: 'GET', url: `/v1/origins/${after}`, headers: auth(u) });
    expect(origin.statusCode).toBe(200);
    expect(origin.json().excerpt).toContain('strideImportVersion');
  });

  it('rollbackdan keyin ham saqlanadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const before = await originOf(u, planId, 'tez-yurish');

    await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'x', ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 35 } }] },
    });
    const back = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/rollback`, headers: auth(u), payload: { versionId: planVersionId },
    });
    expect(back.statusCode).toBe(200);
    expect(await originOf(u, planId, 'tez-yurish')).toBe(before);
  });

  it('AI kelib chiqishni o‘zgartira olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const before = await originOf(u, planId, 'tez-yurish');

    const { createProposal } = await import('../../src/domain/proposal-service.js');
    const prop = await createProposal(pool, { userId: u.userId, timezone: 'Asia/Tashkent', origin: 'mcp' }, {
      planId, baseVersionId: planVersionId, title: 'x', summary: 'x',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences',
      // `originId` op maydonlari ro'yxatida yo'q — sxema uni qabul qilmaydi.
      ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 25, originId: null } as never }],
      unverifiedClaims: [],
    });
    await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });
    expect(await originOf(u, planId, 'tez-yurish')).toBe(before);
  });

  it('MCP get_action_sources tahrirdan keyin ham kelib chiqishni beradi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importShared(u);
    await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'health_records', granted: true } });
    await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'x', ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 35 } }] },
    });

    const { buildMcpServer } = await import('../../src/mcp/server.js');
    const server = buildMcpServer({
      userId: u.userId, timezone: 'Asia/Tashkent', kind: 'mcp',
      grantId: '00000000-0000-0000-0000-000000000000', clientId: null,
      scopes: ['plan:read', 'sources:read'], audience: null, consentOk: true,
    });
    // Ichki vosita ro'yxatidan foydalanamiz (to'liq protokol testi `mcp.test.ts` da).
    const registered = (server as unknown as {
      _registeredTools: Record<string, { handler: (args: unknown, extra: unknown) => Promise<unknown> }>;
    })._registeredTools;
    const tool = registered.get_action_sources;
    expect(tool).toBeTruthy();
    const res = await tool!.handler({ actionStableKey: 'tez-yurish' }, {});
    const payload = JSON.parse((res as { content: Array<{ text: string }> }).content[0]!.text);
    expect(payload.error).toBeUndefined();
    expect(payload.origin).toBeTruthy();
    expect(payload.origin.excerpt).toContain('strideImportVersion');
  });
});
