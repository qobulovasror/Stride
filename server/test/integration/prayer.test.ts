import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, newUser, pool, testApp } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

describe('namoz vaqtlari', () => {
  it('tartibi buzilgan kun rad etiladi; qo‘lda tuzatish faqat kiritilgan vaqtni almashtiradi', async () => {
    const a = await testApp();
    const u = await newUser();
    const s = await a.inject({ method: 'POST', url: '/v1/prayer/schedule', headers: auth(u), payload: { city: 'Toshkent', method: 'Muslim World League' } });
    const scheduleId = s.json().schedule.id as string;
    const bad = await a.inject({
      method: 'POST', url: '/v1/prayer/times', headers: auth(u),
      payload: { scheduleId, days: [{ on: '2026-10-01', fajr: '12:30', dhuhr: '05:12' }] },
    });
    expect(bad.statusCode).toBe(400);
    expect(bad.json().detail.dates).toEqual(['2026-10-01']);

    await a.inject({
      method: 'POST', url: '/v1/prayer/times', headers: auth(u),
      payload: { scheduleId, days: [{ on: '2026-10-01', fajr: '05:12', dhuhr: '12:30', isha: '19:50' }] },
    });
    await a.inject({
      method: 'POST', url: '/v1/prayer/times', headers: auth(u),
      payload: { scheduleId, enteredBy: 'user', days: [{ on: '2026-10-01', isha: '19:55' }] },
    });
    const r = await pool.query(`select fajr::text, dhuhr::text, isha::text from prayer_times where user_id=$1 and on_date='2026-10-01'`, [u.userId]);
    expect(r.rows[0]).toEqual({ fajr: '05:12:00', dhuhr: '12:30:00', isha: '19:55:00' });
  });
});
