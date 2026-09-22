import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import { ensureHorizon } from '../../src/db/horizon.js';
import { addDays, todayIn } from '../../src/domain/dates.js';

afterAll(async () => { await closeApp(); await pool.end(); });

const TZ = 'Asia/Tashkent';

async function occurrenceCount(userId: string): Promise<number> {
  const r = await pool.query(
    'select count(*)::int as n from scheduled_occurrences where user_id=$1 and archived_at is null', [userId],
  );
  return r.rows[0].n as number;
}

async function lastDate(userId: string): Promise<string> {
  const r = await pool.query(
    'select max(scheduled_date)::text as d from scheduled_occurrences where user_id=$1 and archived_at is null', [userId],
  );
  return r.rows[0].d as string;
}

/** R6 regressiyasi: tahrirsiz davom ettirilgan reja ufqdan keyin bo'sh qolmasligi kerak. */
describe('aylanuvchi ufq', () => {
  it('35 kun o‘tgach reja tahririsiz keyingi sessiyalar yaratiladi', async () => {
    const u = await newUser(TZ);
    await importSampleJson(u);
    const today = todayIn(TZ);
    const initialLast = await lastDate(u.userId);
    expect(initialLast).toBe(addDays(today, 28));

    // Vaqt 35 kun oldinga surildi.
    const later = addDays(today, 35);
    const res = await ensureHorizon(pool, { userId: u.userId, today: later });
    expect(res[0]!.skipped).toBe(false);
    expect(res[0]!.inserted).toBeGreaterThan(0);
    expect(await lastDate(u.userId)).toBe(addDays(later, 28));
  });

  it('takroriy chaqiruv dublikat bermaydi', async () => {
    const u = await newUser(TZ);
    await importSampleJson(u);
    const later = addDays(todayIn(TZ), 35);

    await ensureHorizon(pool, { userId: u.userId, today: later });
    const afterFirst = await occurrenceCount(u.userId);
    const second = await ensureHorizon(pool, { userId: u.userId, today: later });
    expect(second[0]!.skipped).toBe(true);
    expect(await occurrenceCount(u.userId)).toBe(afterFirst);
  });

  it('o‘tmishdagi qaydlar va ko‘chirilgan sessiyalar tegilmaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    await importSampleJson(u);
    const today = todayIn(TZ);

    const list = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const occ = (list.json().occurrences as Array<{ id: string }>)[0]!;
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'evt-horizon-0001', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
    });
    // Ertangi bitta sessiyani uzoqqa ko'chiramiz.
    const tomorrow = await a.inject({ method: 'GET', url: `/v1/today?date=${addDays(today, 1)}`, headers: auth(u) });
    const moved = (tomorrow.json().occurrences as Array<{ id: string }>)[0]!;
    await a.inject({
      method: 'POST', url: `/v1/occurrences/${moved.id}/move`, headers: auth(u),
      payload: { toDate: addDays(today, 20) },
    });

    await ensureHorizon(pool, { userId: u.userId, today: addDays(today, 35) });

    const done = await pool.query('select status from scheduled_occurrences where id=$1', [occ.id]);
    expect(done.rows[0].status).toBe('done');
    const movedRow = await pool.query('select scheduled_date::text as d, moved_count from scheduled_occurrences where id=$1', [moved.id]);
    expect(movedRow.rows[0].d).toBe(addDays(today, 20));
    expect(movedRow.rows[0].moved_count).toBe(1);
    const events = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [u.userId]);
    expect(events.rows[0].n).toBe(1);
  });

  it('/v1/today o‘qishi ufqni uzaytiradi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    await importSampleJson(u);
    // Ufqni sun'iy ravishda qisqartiramiz: kelajakdagi sessiyalarni olib tashlaymiz.
    const today = todayIn(TZ);
    await pool.query(
      'delete from scheduled_occurrences where user_id=$1 and scheduled_date > $2', [u.userId, addDays(today, 3)],
    );
    expect(await lastDate(u.userId)).toBe(addDays(today, 3));

    const res = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    expect(res.statusCode).toBe(200);
    expect(await lastDate(u.userId)).toBe(addDays(today, 28));
  });
});

/** S4: bitta sessiyani uzoqqa ko'chirish ufq generatsiyasini to'xtatmasligi kerak. */
describe('S4 — ko‘chirilgan sessiya ufqni bloklamaydi', () => {
  it('uzoqqa ko‘chirilgan sessiya bo‘lsa ham kundalik amallar yaratiladi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    await importSampleJson(u);
    const today = todayIn(TZ);

    // Bitta sessiyani ancha uzoqqa ko'chiramiz (reviewdagi ssenariy).
    const list = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const occ = (list.json().occurrences as Array<{ id: string; action_stable_key: string }>)
      .find((o) => o.action_stable_key === 'nonushta')!;
    const farDate = addDays(today, 71);
    await a.inject({
      method: 'POST', url: `/v1/occurrences/${occ.id}/move`, headers: auth(u), payload: { toDate: farDate },
    });
    expect(await lastDate(u.userId)).toBe(farDate);

    // 35 kun o'tdi: kundalik amallar uchun yangi sessiyalar kerak.
    const later = addDays(today, 35);
    const res = await ensureHorizon(pool, { userId: u.userId, today: later });
    expect(res[0]!.skipped).toBe(false);

    const daily = await pool.query(
      `select count(*)::int as n from scheduled_occurrences
        where user_id=$1 and action_stable_key='uyqu-tayyorgarligi'
          and scheduled_date between $2 and $3 and archived_at is null`,
      [u.userId, addDays(later, 1), addDays(later, 28)],
    );
    expect(daily.rows[0].n).toBeGreaterThan(20);

    // Ko'chirilgan sessiya o'z joyida qoladi.
    const moved = await pool.query('select scheduled_date::text as d, moved_count from scheduled_occurrences where id=$1', [occ.id]);
    expect(moved.rows[0].d).toBe(farDate);
    expect(moved.rows[0].moved_count).toBe(1);
  });

  it('kelajakdagi yagona (`once`) amal ham ufqni bloklamaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const today = todayIn(TZ);
    const far = addDays(today, 90);
    const created = await a.inject({
      method: 'POST', url: '/v1/plans', headers: auth(u),
      payload: {
        goal: { title: 'Aralash', domain: 'other' },
        phases: [{ stableKey: 'p', title: 'P', horizon: 'near', status: 'confirmed' }],
        actions: [
          { stableKey: 'kundalik', phaseKey: 'p', title: 'Kundalik', domain: 'other', scheduleRule: { kind: 'daily', time: '09:00' } },
          { stableKey: 'bir-marta', phaseKey: 'p', title: 'Bir marta', domain: 'other', scheduleRule: { kind: 'once', on: far, time: '10:00' } },
        ],
      },
    });
    expect(created.statusCode).toBe(201);
    // `once` amal ufqdan tashqarida, shuning uchun hali yaratilmagan.
    expect(await lastDate(u.userId)).toBe(addDays(today, 28));

    const later = addDays(today, 20);
    await ensureHorizon(pool, { userId: u.userId, today: later });
    const daily = await pool.query(
      `select max(scheduled_date)::text as d from scheduled_occurrences
        where user_id=$1 and action_stable_key='kundalik' and archived_at is null`, [u.userId],
    );
    expect(daily.rows[0].d).toBe(addDays(later, 28));
  });

  it('chetlanish (override) va qaydlar ufq uzayganda saqlanadi', async () => {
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

    await ensureHorizon(pool, { userId: u.userId, today: addDays(today, 35) });

    const overridden = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const row = (overridden.json().occurrences as Array<{ action_stable_key: string; duration_min: number }>)
      .find((o) => o.action_stable_key === 'uyqu-tayyorgarligi')!;
    expect(row.duration_min).toBe(5);
  });
});

/**
 * T1: ufqni uzaytirish reja tahriri emas. Uzoqqa ko'chirilgan sessiya
 * yangi intervalning kalitlari ichida bo'lmaydi, lekin u arxivlanmasligi kerak.
 */
describe('T1 — ufq uzayishi ko‘chirilgan sessiyani arxivlamaydi', () => {
  it('ko‘chirilgan sessiya archived_at=null bo‘lib qoladi va API javobida ko‘rinadi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    await importSampleJson(u);
    const today = todayIn(TZ);

    const list = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const occ = (list.json().occurrences as Array<{ id: string; action_stable_key: string }>)
      .find((o) => o.action_stable_key === 'nonushta')!;
    const farDate = addDays(today, 71);
    await a.inject({
      method: 'POST', url: `/v1/occurrences/${occ.id}/move`, headers: auth(u), payload: { toDate: farDate },
    });

    // Vaqt oldinga surildi: qamrov farDate dan oldin tugaydi, shuning uchun
    // yangi interval ko'chirilgan sessiyaning kalitini o'z ichiga olmaydi.
    const later = addDays(today, 35);
    await ensureHorizon(pool, { userId: u.userId, today: later });

    const row = await pool.query(
      'select scheduled_date::text as d, original_date::text as o, archived_at, moved_count from scheduled_occurrences where id=$1',
      [occ.id],
    );
    expect(row.rows[0].archived_at).toBeNull();
    expect(row.rows[0].d).toBe(farDate);
    expect(row.rows[0].o).toBe(today);
    expect(row.rows[0].moved_count).toBe(1);

    // API javobi `archived_at is null` bilan filtrlaydi — sessiya ko'rinishi kerak.
    const range = await a.inject({
      method: 'GET', url: `/v1/occurrences?from=${farDate}&to=${farDate}`, headers: auth(u),
    });
    const ids = (range.json().occurrences as Array<{ id: string }>).map((o) => o.id);
    expect(ids).toContain(occ.id);

    // Ufq uzayishining o'z vazifasi ham bajarilgan bo'lsin.
    const daily = await pool.query(
      `select count(*)::int as n from scheduled_occurrences
        where user_id=$1 and action_stable_key='uyqu-tayyorgarligi'
          and scheduled_date between $2 and $3 and archived_at is null`,
      [u.userId, addDays(later, 1), addDays(later, 28)],
    );
    expect(daily.rows[0].n).toBeGreaterThan(20);
  });

  it('reja tahriri esa olib tashlangan amalning kelajakdagi sessiyalarini arxivlaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId, planVersionId } = await importSampleJson(u);
    const today = todayIn(TZ);

    const { createProposal } = await import('../../src/domain/proposal-service.js');
    const prop = await createProposal(pool, { userId: u.userId, timezone: TZ, origin: 'ai_chat' }, {
      planId, baseVersionId: planVersionId, title: 'Nonushtani olib tashlash', summary: 'x',
      assumptions: [], evidenceClaimIds: [], sourceIds: [], scope: 'future_occurrences',
      ops: [{ op: 'remove_action', stableKey: 'nonushta', reason: 'kerak emas' }],
      unverifiedClaims: [],
    });
    await a.inject({ method: 'POST', url: `/v1/proposals/${prop.id}/decide`, headers: auth(u), payload: { decision: 'accept' } });

    const future = await pool.query(
      `select count(*)::int as n from scheduled_occurrences
        where user_id=$1 and action_stable_key='nonushta' and scheduled_date > $2 and archived_at is null`,
      [u.userId, today],
    );
    expect(future.rows[0].n).toBe(0);
  });
});
