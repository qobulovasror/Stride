import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import { addDays, todayIn } from '../../src/domain/dates.js';
import type { TestUser } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

const TZ = 'Asia/Tashkent';

async function proposeDuration(u: TestUser, planId: string, baseVersionId: string, scope: string, durationMin: number) {
  const { createProposal } = await import('../../src/domain/proposal-service.js');
  return createProposal(pool, { userId: u.userId, timezone: TZ, origin: 'ai_chat' }, {
    planId, baseVersionId,
    title: `Davomiylikni ${durationMin} daqiqaga o‘zgartirish`,
    summary: 'test', assumptions: [], evidenceClaimIds: [], sourceIds: [],
    scope: scope as 'today' | 'future_occurrences' | 'phase_rule',
    ops: [{ op: 'update_action', stableKey: 'uyqu-tayyorgarligi', fields: { durationMin } }],
    unverifiedClaims: [],
  });
}

async function durationOn(u: TestUser, date: string): Promise<number | null> {
  const a = await testApp();
  const res = await a.inject({ method: 'GET', url: `/v1/today?date=${date}`, headers: auth(u) });
  const occ = (res.json().occurrences as Array<{ action_stable_key: string; duration_min: number | null }>)
    .find((o) => o.action_stable_key === 'uyqu-tayyorgarligi');
  return occ ? occ.duration_min : null;
}

/** R3 regressiyasi: `scope` haqiqiy domen semantikasi bo'lishi kerak. */
describe('taklif doirasi', () => {
  it('"faqat bugun" ertangi sessiyani o‘zgartirmaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);
    const today = todayIn(TZ);
    const tomorrow = addDays(today, 1);

    expect(await durationOn(u, today)).toBe(15);
    expect(await durationOn(u, tomorrow)).toBe(15);

    const prop = await proposeDuration(u, planId, planVersionId, 'today', 5);
    const decided = await a.inject({
      method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(decided.statusCode).toBe(200);

    expect(await durationOn(u, today)).toBe(5);
    expect(await durationOn(u, tomorrow)).toBe(15);

    // Reja versiyasi o'zgarmaydi: bu faqat bugungi chetlanish.
    const plan = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(plan.json().plan.current_version_id).toBe(planVersionId);
    expect(plan.json().snapshot.actions.find((x: { stableKey: string }) => x.stableKey === 'uyqu-tayyorgarligi').durationMin).toBe(15);
  });

  it('"bundan keyingi takrorlar" ertaga ham qo‘llanadi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);
    const today = todayIn(TZ);

    const prop = await proposeDuration(u, planId, planVersionId, 'future_occurrences', 40);
    await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });

    expect(await durationOn(u, addDays(today, 1))).toBe(40);
    expect(await durationOn(u, addDays(today, 7))).toBe(40);

    const plan = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(plan.json().plan.current_version_id).not.toBe(planVersionId);
  });

  it('"faqat bugun" doirasida reja tuzilmasini o‘zgartirib bo‘lmaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);
    const { createProposal } = await import('../../src/domain/proposal-service.js');
    const prop = await createProposal(pool, { userId: u.userId, timezone: TZ, origin: 'ai_chat' }, {
      planId, baseVersionId: planVersionId, title: 'Yangi amal', summary: 'test',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'today',
      ops: [{
        op: 'add_action',
        action: {
          stableKey: 'yangi', title: 'Yangi', domain: 'other', whyIsAiGuess: false,
          howSteps: [], trackedMetrics: [], evidenceClaimIds: [], lockedByUser: false,
          scheduleRule: { kind: 'daily' },
        },
      }],
      unverifiedClaims: [],
    });
    const res = await a.inject({
      method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(res.statusCode).toBeGreaterThanOrEqual(400);
  });

  it('bugungi chetlanish qayd etilgan sessiyani buzmaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);
    const today = todayIn(TZ);

    const list = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const occ = (list.json().occurrences as Array<{ id: string; action_stable_key: string }>)
      .find((o) => o.action_stable_key === 'uyqu-tayyorgarligi')!;
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'evt-scope-00001', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
    });

    const prop = await proposeDuration(u, planId, planVersionId, 'today', 5);
    await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });

    const events = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [u.userId]);
    expect(events.rows[0].n).toBe(1);
    const after = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const same = (after.json().occurrences as Array<{ id: string; status: string }>).find((o) => o.id === occ.id)!;
    expect(same.status).toBe('done');
  });
});

/** S5: bir kunlik chetlanish boshqa takliflarni noto'g'ri eskirtirmasligi kerak. */
describe('S5 — takliflarning eskirishi', () => {
  async function pendingProposal(u: TestUser, planId: string, baseVersionId: string, key: string, title: string) {
    const { createProposal } = await import('../../src/domain/proposal-service.js');
    return createProposal(pool, { userId: u.userId, timezone: TZ, origin: 'ai_chat' }, {
      planId, baseVersionId, title, summary: title,
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences',
      ops: [{ op: 'update_action', stableKey: key, fields: { durationMin: 42 } }],
      unverifiedClaims: [],
    });
  }

  it('bir kunlik chetlanish boshqa taklifni eskirtirmaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);

    const other = await pendingProposal(u, planId, planVersionId, 'nonushta', 'Ertangi ovqat rejasi');
    const todayOnly = await proposeDuration(u, planId, planVersionId, 'today', 5);

    const decided = await a.inject({
      method: 'POST', url: `/v1/proposals/${todayOnly.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(decided.statusCode).toBe(200);
    expect(decided.json().appliedAs).toBe('occurrence_override');

    // Reja versiyasi o'zgarmadi, shuning uchun boshqa taklif hamon qabul qilinadi.
    const view = await a.inject({ method: 'GET', url: `/v1/proposals/${other.id}`, headers: auth(u) });
    expect(view.json().proposal.status).toBe('pending');
    expect(view.json().canAccept).toBe(true);

    const accept = await a.inject({
      method: 'POST', url: `/v1/proposals/${other.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    expect(accept.statusCode).toBe(200);
  });

  it('versiya o‘zgarganda faqat eski bazali takliflar eskiradi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);

    const old = await pendingProposal(u, planId, planVersionId, 'nonushta', 'Eski bazali');
    const applied = await pendingProposal(u, planId, planVersionId, 'tez-yurish', 'Qabul qilinadigan');
    const decided = await a.inject({
      method: 'POST', url: `/v1/proposals/${applied.id}/decide`, headers: auth(u), payload: { decision: 'accept' },
    });
    const newVersion = decided.json().planVersionId as string;

    // Yangi versiyaga asoslangan taklif qabul qilinadigan bo'lib qoladi.
    const fresh = await pendingProposal(u, planId, newVersion, 'uyqu-tayyorgarligi', 'Yangi bazali');

    const oldView = await a.inject({ method: 'GET', url: `/v1/proposals/${old.id}`, headers: auth(u) });
    expect(oldView.json().proposal.status).toBe('stale');

    const freshView = await a.inject({ method: 'GET', url: `/v1/proposals/${fresh.id}`, headers: auth(u) });
    expect(freshView.json().proposal.status).toBe('pending');
    expect(freshView.json().canAccept).toBe(true);
  });
});
