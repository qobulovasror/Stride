import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importShared, newUser, pool, testApp } from '../helpers.js';
import type { TestUser } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

async function makeProposal(u: TestUser, planId: string, baseVersionId: string, title = 'Yuklamani oshirish') {
  const { createProposal } = await import('../../src/domain/proposal-service.js');
  return createProposal(pool, { userId: u.userId, timezone: 'Asia/Tashkent', origin: 'ai_chat' }, {
    planId, baseVersionId, title, summary: 'Yelka pressini 3x10 ga oshirish',
    rationale: 'Oxirgi ikki haftada barcha sessiyalar bajarilgan',
    assumptions: ['Tiklanish yetarli'], evidenceClaimIds: [], sourceIds: [],
    scope: 'future_occurrences',
    ops: [{
      op: 'update_action', stableKey: 'ertalabki-kuch-mashqi',
      fields: { plannedQuantity: { exercises: [{ name: 'Yelka pressi', sets: 3, reps: 10, weightKg: 8 }] } },
    }],
    unverifiedClaims: [{ claim: 'Har hafta 10% oshirish optimal', reason: 'Manba bilan tasdiqlanmagan' }],
  });
}

describe('taklif va versiyalar', () => {
  it('tasdiq paytida eskirgan taklif bazada ham "stale" bo‘lib qoladi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const first = await makeProposal(u, planId, planVersionId, 'Birinchi');
    const second = await makeProposal(u, planId, planVersionId, 'Ikkinchi');
    await a.inject({ method: 'POST', url: `/v1/proposals/${first.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });
    // Poyga holatini takrorlash: ikkinchi taklif hali "pending" ko'rinib turibdi.
    await pool.query(`update change_proposals set status='pending' where id=$1`, [second.id]);
    const r = await a.inject({ method: 'POST', url: `/v1/proposals/${second.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });
    expect(r.statusCode).toBe(409);
    const st = await pool.query('select status from change_proposals where id=$1', [second.id]);
    expect(st.rows[0].status).toBe('stale');
  });

  it('rad etish rejani o‘zgartirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const prop = await makeProposal(u, planId, planVersionId);

    const res = await a.inject({
      method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u),
      payload: { decision: 'reject', declineReason: 'Vaqtim yo‘q', declinePersistence: 'never_again' },
    });
    expect(res.json().status).toBe('rejected');

    const plan = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(plan.json().plan.current_version_id).toBe(planVersionId);

    // "Yana tavsiya qilma" saqlanadi va bekor qilinishi mumkin.
    const prefs = await a.inject({ method: 'GET', url: '/v1/proposal-preferences', headers: auth(u) });
    expect(prefs.json().preferences).toHaveLength(1);
    await a.inject({ method: 'DELETE', url: `/v1/proposal-preferences/${prefs.json().preferences[0].id}`, headers: auth(u) });
    const after = await a.inject({ method: 'GET', url: '/v1/proposal-preferences', headers: auth(u) });
    expect(after.json().preferences).toHaveLength(0);
  });

  it('qabul qilish atomar yangi versiya yaratadi va tarixni saqlaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const prop = await makeProposal(u, planId, planVersionId);

    const res = await a.inject({
      method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(res.json().status).toBe('accepted');
    const newVersion = res.json().planVersionId as string;
    expect(newVersion).not.toBe(planVersionId);

    const versions = await a.inject({ method: 'GET', url: `/v1/plans/${planId}/versions`, headers: auth(u) });
    expect(versions.json().versions).toHaveLength(2);
    expect(versions.json().versions[0]).toMatchObject({ version_no: 2, is_current: true, author: 'ai_chat' });

    const diff = await a.inject({ method: 'GET', url: `/v1/plans/${planId}/versions/${newVersion}/diff`, headers: auth(u) });
    expect(diff.json().diff.changedActions[0].stableKey).toBe('ertalabki-kuch-mashqi');

    // Eski versiya mazmuni o'zgarmagan.
    const old = await pool.query(
      `select planned_quantity from action_definitions where plan_version_id=$1 and stable_key='ertalabki-kuch-mashqi'`,
      [planVersionId],
    );
    expect(old.rows[0].planned_quantity.exercises[0].reps).toBe(8);
  });

  it('eskirgan taklif yangi tahrirni bosib ketmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const stalePro = await makeProposal(u, planId, planVersionId, 'Eskiradigan taklif');

    // Foydalanuvchi qo'lda tahrir qiladi -> yangi versiya.
    const edit = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'Nomni o‘zgartirish', ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { title: 'Yurish' } }] },
    });
    expect(edit.json().status).toBe('accepted');

    const view = await a.inject({ method: 'GET', url: `/v1/proposals/${stalePro.id}`, headers: auth(u) });
    expect(view.json().isStale).toBe(true);
    expect(view.json().canAccept).toBe(false);

    const accept = await a.inject({
      method: 'POST', url: `/v1/proposals/${stalePro.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(accept.statusCode).toBe(409);
    expect(accept.json().error).toMatch(/stale|conflict/);
  });

  it('bir vaqtda ikki tasdiq: faqat bittasi o‘tadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const p1 = await makeProposal(u, planId, planVersionId, 'Birinchi');
    const p2 = await makeProposal(u, planId, planVersionId, 'Ikkinchi');

    const [r1, r2] = await Promise.all([
      a.inject({ method: 'POST', url: `/v1/proposals/${p1.id}/decide`, headers: auth(u), payload: { decision: 'accept' } }),
      a.inject({ method: 'POST', url: `/v1/proposals/${p2.id}/decide`, headers: auth(u), payload: { decision: 'accept' } }),
    ]);
    const codes = [r1.statusCode, r2.statusCode].sort();
    expect(codes).toEqual([200, 409]);

    const versions = await a.inject({ method: 'GET', url: `/v1/plans/${planId}/versions`, headers: auth(u) });
    expect(versions.json().versions).toHaveLength(2);
  });

  it('rollback tarixiy bajarish qaydlarini o‘chirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);

    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const occ = today.json().occurrences[0];
    expect(occ).toBeTruthy();
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'ev-rollback-1', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
    });

    const prop = await makeProposal(u, planId, planVersionId);
    const accepted = await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });
    expect(accepted.statusCode).toBe(200);

    const back = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/rollback`, headers: auth(u), payload: { versionId: planVersionId },
    });
    expect(back.statusCode).toBe(200);

    const events = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [u.userId]);
    expect(events.rows[0].n).toBe(1);

    const versions = await a.inject({ method: 'GET', url: `/v1/plans/${planId}/versions`, headers: auth(u) });
    expect(versions.json().versions).toHaveLength(3);
    expect(versions.json().versions[0].author).toBe('rollback');
  });

  it('o‘tmishga qo‘yilgan kuchga kirish sanasi bugunga siljiydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId, planVersionId } = await importShared(u);
    const { createProposal } = await import('../../src/domain/proposal-service.js');
    const prop = await createProposal(pool, { userId: u.userId, timezone: 'Asia/Tashkent', origin: 'mcp' }, {
      planId, baseVersionId: planVersionId, title: 'Eski sana', summary: 'test',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences',
      effectiveFrom: '2020-01-01',
      ops: [{ op: 'update_action', stableKey: 'tez-yurish', fields: { durationMin: 45 } }],
      unverifiedClaims: [],
    });
    expect(prop.effectiveFrom).not.toBe('2020-01-01');
  });
});
