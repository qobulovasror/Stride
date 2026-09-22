import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import { addDays, todayIn } from '../../src/domain/dates.js';

afterAll(async () => { await closeApp(); await pool.end(); });

const TZ = 'Asia/Tashkent';

/**
 * T2: interval javobi mijoz keshining asosiy manbai (eslatmalar, offline ko'rish).
 * Shuning uchun u `/v1/today` bilan AYNI to'liq ko'rinishni qaytarishi kerak.
 */
describe('T2 — /v1/occurrences to‘liq sessiya ko‘rinishini qaytaradi', () => {
  it('yo‘riqnoma, miqdor, maqsad, manba va qaydlar interval javobida ham bor', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    await importSampleJson(u);
    const today = todayIn(TZ);

    const todayRes = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const todayRow = (todayRes.json().occurrences as Array<Record<string, unknown>>)
      .find((o) => o.action_stable_key === 'nonushta')!;

    // Bitta qayd yozamiz — u ham interval javobida ko'rinishi kerak.
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: {
        completions: [{
          clientEventId: 'evt-range-000001', occurrenceId: todayRow.id as string,
          status: 'done', recordedAt: new Date().toISOString(),
        }],
      },
    });

    const range = await a.inject({
      method: 'GET', url: `/v1/occurrences?from=${today}&to=${addDays(today, 7)}`, headers: auth(u),
    });
    const rangeRow = (range.json().occurrences as Array<Record<string, unknown>>)
      .find((o) => o.id === todayRow.id)!;

    for (const field of ['how_steps', 'planned_quantity', 'purpose', 'why_for_you', 'tracked_metrics',
      'minimal_variant', 'equipment', 'preparation', 'origin_id', 'locked_by_user', 'events']) {
      expect(rangeRow, `interval javobida '${field}' yo‘q`).toHaveProperty(field);
    }
    expect(rangeRow.how_steps).toEqual(todayRow.how_steps);
    expect(rangeRow.planned_quantity).toEqual(todayRow.planned_quantity);
    expect(rangeRow.purpose).toBe(todayRow.purpose);
    expect((rangeRow.events as unknown[]).length).toBe(1);
  });

  it('chetlanish (override) interval javobida ham qo‘llanadi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);
    const today = todayIn(TZ);

    const { createProposal } = await import('../../src/domain/proposal-service.js');
    const prop = await createProposal(pool, { userId: u.userId, timezone: TZ, origin: 'ai_chat' }, {
      planId, baseVersionId: planVersionId, title: 'Bugun qisqaroq', summary: 'x',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'today',
      ops: [{ op: 'update_action', stableKey: 'uyqu-tayyorgarligi', fields: { durationMin: 5 } }],
      unverifiedClaims: [],
    });
    await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });

    const range = await a.inject({
      method: 'GET', url: `/v1/occurrences?from=${today}&to=${today}`, headers: auth(u),
    });
    const row = (range.json().occurrences as Array<Record<string, unknown>>)
      .find((o) => o.action_stable_key === 'uyqu-tayyorgarligi')!;
    expect(row.duration_min).toBe(5);
  });
});
