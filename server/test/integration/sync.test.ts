import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

describe('offline sync va qaydlar', () => {
  it('sxemaga mos kelmagan bitta qayd qolganlarini to‘smaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const occ = (await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) })).json().occurrences;
    const now = new Date().toISOString();
    const r = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: {
        completions: [
          { clientEventId: 'evt-too-long-note', occurrenceId: occ[0].id, status: 'done', note: 'x'.repeat(2001), recordedAt: now },
          { clientEventId: 'evt-good-00000001', occurrenceId: occ[1].id, status: 'done', recordedAt: now },
        ],
      },
    });
    expect(r.statusCode).toBe(200);
    expect(r.json().applied).toEqual(['evt-good-00000001']);
    expect(r.json().rejected).toEqual([{ clientEventId: 'evt-too-long-note', reason: 'invalid: note' }]);
  });

  it('qayta yuborilgan navbat dublikat yaratmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const occ = today.json().occurrences[0];

    const payload = {
      completions: [{
        clientEventId: 'evt-offline-0001', occurrenceId: occ.id, status: 'done',
        actualPayload: { exercises: [{ name: 'Yelka pressi', sets: [{ reps: 8, weightKg: 8 }, { reps: 7, weightKg: 8 }] }] },
        difficulty: 3, recordedAt: new Date().toISOString(), deviceId: 'dev-a',
      }],
      measurements: [{ clientEventId: 'evt-measure-0001', metric: 'weight_kg', value: 72.5, unit: 'kg', recordedAt: new Date().toISOString() }],
    };
    const first = await a.inject({ method: 'POST', url: '/v1/records/sync', headers: auth(u), payload });
    expect(first.json().applied).toEqual(['evt-offline-0001', 'evt-measure-0001']);

    const second = await a.inject({ method: 'POST', url: '/v1/records/sync', headers: auth(u), payload });
    expect(second.json().duplicates).toEqual(['evt-offline-0001', 'evt-measure-0001']);
    expect(second.json().applied).toEqual([]);

    const n = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [u.userId]);
    expect(n.rows[0].n).toBe(1);
  });

  it('zid qaydlar jim bosilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const occ = today.json().occurrences[0];

    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'evt-device-a-001', occurrenceId: occ.id, status: 'done', recordedAt: '2026-09-21T06:00:00.000Z', deviceId: 'a' }] },
    });
    const conflicting = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'evt-device-b-001', occurrenceId: occ.id, status: 'skipped', recordedAt: '2026-09-21T06:05:00.000Z', deviceId: 'b' }] },
    });
    expect(conflicting.json().conflicts).toHaveLength(1);

    const view = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const o = view.json().occurrences.find((x: { id: string }) => x.id === occ.id);
    expect(o.has_conflict).toBe(true);
    expect(o.events).toHaveLength(2);

    const resolved = await a.inject({
      method: 'POST', url: '/v1/records/resolve-conflict', headers: auth(u),
      payload: { occurrenceId: occ.id, keepEventId: o.events[0].id },
    });
    expect(resolved.statusCode).toBe(200);
    const after = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const o2 = after.json().occurrences.find((x: { id: string }) => x.id === occ.id);
    expect(o2.has_conflict).toBe(false);
    expect(o2.events).toHaveLength(1);
  });

  it('ko‘chirish yangi sessiya yaratmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    const before = await pool.query('select count(*)::int as n from scheduled_occurrences where user_id=$1', [u.userId]);
    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const occ = today.json().occurrences[0];

    const moved = await a.inject({
      method: 'POST', url: `/v1/occurrences/${occ.id}/move`, headers: auth(u), payload: { toDate: '2026-12-01' },
    });
    expect(moved.json().occurrence.moved_count).toBe(1);
    expect(moved.json().occurrence.original_date).not.toBe('2026-12-01');

    const after = await pool.query('select count(*)::int as n from scheduled_occurrences where user_id=$1', [u.userId]);
    expect(after.rows[0].n).toBe(before.rows[0].n);
    void planId;
  });

  it('uyqu bo‘laklari yarim tundan o‘tadi va bir sanaga yig‘iladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const res = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: {
        sleepSegments: [
          { clientEventId: 'evt-sleep-0001', startAt: '2026-09-21T18:00:00.000Z', endAt: '2026-09-21T23:30:00.000Z', kind: 'main' },
          { clientEventId: 'evt-sleep-0002', startAt: '2026-09-22T00:10:00.000Z', endAt: '2026-09-22T02:00:00.000Z', kind: 'post_fajr' },
        ],
      },
    });
    expect(res.json().applied).toHaveLength(2);
    const rows = await pool.query('select attributed_date, count(*)::int as n from sleep_segments where user_id=$1 group by 1', [u.userId]);
    expect(rows.rows).toHaveLength(1);
    expect(String(rows.rows[0].attributed_date)).toBe('2026-09-22');
  });

  it('boshqa hisobning sessiyasiga qayd yozib bo‘lmaydi', async () => {
    const a = await testApp();
    const owner = await newUser();
    const stranger = await newUser();
    await importSampleJson(owner);
    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(owner) });
    const occ = today.json().occurrences[0];

    const res = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(stranger),
      payload: { completions: [{ clientEventId: 'evt-stranger-001', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
    });
    // R8 dan keyin: butun navbat yiqilmaydi, faqat shu yozuv rad etiladi.
    expect(res.statusCode).toBe(200);
    expect(res.json().applied).toEqual([]);
    expect(res.json().rejected).toHaveLength(1);
    const written = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [stranger.userId]);
    expect(written.rows[0].n).toBe(0);
  });

  it('hisoblar bir-birining rejasini ko‘rmaydi', async () => {
    const a = await testApp();
    const owner = await newUser();
    const stranger = await newUser();
    const { planId } = await importSampleJson(owner);

    expect((await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(stranger) })).statusCode).toBe(404);
    expect((await a.inject({ method: 'GET', url: '/v1/plans', headers: auth(stranger) })).json().plans).toHaveLength(0);
    expect((await a.inject({ method: 'GET', url: '/v1/today', headers: auth(stranger) })).json().occurrences).toHaveLength(0);
  });

  it('statistika qisman/qaydsiz/dam ni farqlaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const occs = today.json().occurrences;
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'evt-partial-0001', occurrenceId: occs[0].id, status: 'partial', recordedAt: new Date().toISOString() }] },
    });
    await a.inject({ method: 'POST', url: `/v1/occurrences/${occs[1].id}/rest`, headers: auth(u) });

    const date = today.json().date as string;
    const stats = await a.inject({ method: 'GET', url: `/v1/stats/summary?from=${date}&to=${date}`, headers: auth(u) });
    const s = stats.json().summary;
    expect(s.counts.partial).toBe(1);
    expect(s.counts.rest).toBe(1);
    expect(s.notes.some((n: string) => n.includes('Qisman'))).toBe(true);
    expect(stats.json().dataScope.from).toBe(date);
  });
});
