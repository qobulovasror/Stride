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
