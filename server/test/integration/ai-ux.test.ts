import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { auth, closeApp, importShared, newUser, pool, testApp } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import type { AiProvider } from '../../src/ai/provider.js';
import { createProposal } from '../../src/domain/proposal-service.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

function replyWith(json: unknown): AiProvider {
  return { name: 'f', model: 'f', isReal: false, async complete() { return { json, usage: { inputTokens: 1, outputTokens: 1 }, provider: 'f', model: 'f' }; } };
}

describe('P8: AI UX', () => {
  it('taklifdan faqat tanlangan operatsiyalar qo‘llanadi, AI qoidalari saqlanadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const prop = await createProposal(pool, { userId: u.userId, timezone: 'Asia/Tashkent', origin: 'ai_chat' }, {
      planId, baseVersionId: planVersionId, title: 'Ikki o‘zgarish', summary: 's',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences', unverifiedClaims: [],
      ops: [
        { op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 25 } },
        { op: 'update_action', stableKey: 'nonushta', fields: { title: 'Sog‘lom nonushta' } },
      ],
    });
    const detail = await a.inject({ method: 'GET', url: `/v1/proposals/${prop.id}`, headers: auth(u) });
    expect(detail.json().opSummaries).toHaveLength(2);
    expect(detail.json().opSummaries[0]).toMatch(/davomiylik/);

    const bad = await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept', selectedOps: [5] } });
    expect(bad.statusCode).toBe(400);
    const both = await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept', selectedOps: [1], editedOps: [{ op: 'remove_action', stableKey: 'tez-yurish' }] } });
    expect(both.statusCode).toBe(400);
    const r = await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept', selectedOps: [1] } });
    expect(r.statusCode).toBe(200);
    const row = await pool.query('select accepted_ops from change_proposals where id=$1', [prop.id]);
    expect(row.rows[0].accepted_ops).toEqual([1]);
    const plan = (await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) })).json();
    const acts = plan.snapshot.actions as Array<{ stableKey: string; title: string; durationMin?: number }>;
    expect(acts.find((x) => x.stableKey === 'nonushta')!.title).toBe('Sog‘lom nonushta');
    expect(acts.find((x) => x.stableKey === 'tez-yurish')!.durationMin).toBe(30);
  });

  it('domen qoidasi taklifni rad etsa ham AI javobi saqlanadi va sababi aytiladi; baho qo‘yiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importShared(u);
    setAiProvider(replyWith({
      reply: 'Mashqni kuchaytiramiz',
      proposal: { title: 't', summary: 's', assumptions: [], unverifiedClaims: [], scope: 'future_occurrences',
        ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 90 } }] },
    }));
    const r = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'yurishni ko‘paytiraylik' } });
    expect(r.statusCode).toBe(200);
    expect(r.json().reply).toBe('Mashqni kuchaytiramiz');
    expect(r.json().proposal).toBeNull();
    expect(r.json().proposalError).toMatch(/10%/);
    const id = r.json().messageId as string;
    expect((await a.inject({ method: 'POST', url: `/v1/ai/messages/${id}/feedback`, headers: auth(u), payload: { helpful: false } })).statusCode).toBe(200);
    const row = await pool.query('select feedback from chat_messages where id=$1', [id]);
    expect(row.rows[0].feedback).toBe(-1);
    const other = await newUser();
    expect((await a.inject({ method: 'POST', url: `/v1/ai/messages/${id}/feedback`, headers: auth(other), payload: { helpful: true } })).statusCode).toBe(404);
  });

  it('amal dalillari kuchi bilan qaytadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importShared(u);
    const src = await pool.query(`insert into sources (user_id, title, status) values ($1,'WHO tavsiyasi','active') returning id`, [u.userId]);
    const ids: string[] = [];
    for (const strength of ['unverified', 'source_backed']) {
      ids.push((await pool.query(
        `insert into evidence_claims (user_id, source_id, claim_text, strength) values ($1,$2,$3,$4) returning id`,
        [u.userId, src.rows[0].id, `da'vo ${strength}`, strength],
      )).rows[0].id);
    }
    const e = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'dalil', ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { evidenceClaimIds: ids } }] },
    });
    expect(e.statusCode).toBeLessThan(300);
    const occ = (await pool.query(
      `select id from scheduled_occurrences where user_id=$1 and action_stable_key='tez-yurish' and archived_at is null
        order by scheduled_date desc limit 1`, [u.userId],
    )).rows[0];
    const r = await a.inject({ method: 'GET', url: `/v1/occurrences/${occ.id}/evidence`, headers: auth(u) });
    const claims = r.json().claims as Array<{ strength: string; source_title: string }>;
    expect(claims.map((c) => c.strength)).toEqual(['source_backed', 'unverified']);
    expect(claims[0]!.source_title).toBe('WHO tavsiyasi');
    const other = await newUser();
    expect((await a.inject({ method: 'GET', url: `/v1/occurrences/${occ.id}/evidence`, headers: auth(other) })).json().claims).toEqual([]);
  });
});
