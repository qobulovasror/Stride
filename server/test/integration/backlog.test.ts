import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importShared, newUser, pool, testApp } from '../helpers.js';

afterAll(async () => { await closeApp(); await pool.end(); });

/** Import sessiyalarni bugundan yaratadi: bittasini kechaga suramiz (o'tgan sessiya). */
async function pastOccurrence(userId: string): Promise<{ id: string }> {
  const r = await pool.query(
    `update scheduled_occurrences set scheduled_date = current_date - 2, original_date = current_date - 2
      where id = (select id from scheduled_occurrences where user_id=$1 order by scheduled_date limit 1)
      returning id`, [userId],
  );
  return r.rows[0];
}

describe('P16: maqsadlar, sig‘im, tuzatish va tiklash', () => {
  it('kunlik sig‘im saqlanadi va hafta yuklamasi undan oshgan kunlarni ko‘rsatadi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importShared(u);
    await a.inject({ method: 'PUT', url: '/v1/settings/daily-capacity', headers: auth(u), payload: { minutes: 40 } });
    const load = (await a.inject({ method: 'GET', url: '/v1/plans/load', headers: auth(u) })).json();
    expect(load.capacityMin).toBe(40);
    const mon = load.days.find((d: { weekday: number }) => d.weekday === 1);
    expect(mon.totalMin).toBeGreaterThan(40); // kuch mashqi 20 + uyqu 15 + nonushta 15
    expect(mon.over).toBe(true);
    await a.inject({ method: 'PUT', url: '/v1/settings/daily-capacity', headers: auth(u), payload: { minutes: null } });
    expect((await a.inject({ method: 'GET', url: '/v1/plans/load', headers: auth(u) })).json().capacityMin).toBeNull();
  });

  it('o‘tgan qaydni tuzatish eskisini o‘chirmaydi, sabab auditda; kelajak tuzatilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importShared(u);
    const occ = await pastOccurrence(u.userId);
    await a.inject({ method: 'POST', url: '/v1/records/sync', headers: auth(u), payload: { completions: [{ clientEventId: 'evt-orig-00001', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] } });
    const r = await a.inject({ method: 'POST', url: `/v1/records/${occ.id}/correct`, headers: auth(u), payload: { status: 'partial', reason: 'Aslida yarmini qildim' } });
    expect(r.statusCode).toBe(200);
    const ev = await pool.query('select status, superseded_by from completion_events where occurrence_id=$1 order by recorded_at', [occ.id]);
    expect(ev.rows).toHaveLength(2);
    expect(ev.rows[0].superseded_by).not.toBeNull();
    expect((await pool.query('select status from scheduled_occurrences where id=$1', [occ.id])).rows[0].status).toBe('partial');
    const log = await pool.query(`select detail from audit_log where action='record.correct' and entity_id=$1`, [occ.id]);
    expect(log.rows[0].detail.reason).toBe('Aslida yarmini qildim');
    const future = (await pool.query(`select id from scheduled_occurrences where user_id=$1 and scheduled_date > current_date + 3 limit 1`, [u.userId])).rows[0];
    expect((await a.inject({ method: 'POST', url: `/v1/records/${future.id}/correct`, headers: auth(u), payload: { status: 'done', reason: 'x' } })).statusCode).toBe(400);
    // Qaydsiz o'tgan sessiya tuzatilmaydi — oddiy qayd yo'li bor.
    const empty = await pastOccurrence(u.userId);
    await pool.query('delete from completion_events where occurrence_id=$1', [empty.id]);
    expect((await a.inject({ method: 'POST', url: `/v1/records/${empty.id}/correct`, headers: auth(u), payload: { status: 'done', reason: 'x' } })).statusCode).toBe(409);
  });

  it('eksportdan boshqa hisobga to‘liq tiklash: reja, o‘tgan qayd, o‘lchov, uyqu; qayta tiklash dublikat bermaydi', async () => {
    const a = await testApp();
    const src = await newUser();
    await importShared(src);
    const occ = await pastOccurrence(src.userId);
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(src),
      payload: {
        completions: [{ clientEventId: 'evt-rst-000001', occurrenceId: occ.id, status: 'done', difficulty: 3, note: 'yaxshi', recordedAt: new Date().toISOString() }],
        measurements: [{ clientEventId: 'evt-rst-000002', metric: 'weight_kg', value: 72.5, unit: 'kg', recordedAt: new Date().toISOString() }],
        sleepSegments: [{ clientEventId: 'evt-rst-000003', startAt: '2026-09-20T18:00:00.000Z', endAt: '2026-09-21T01:00:00.000Z', kind: 'main' }],
      },
    });
    const exported = (await a.inject({ method: 'GET', url: '/v1/me/export', headers: auth(src) })).json();
    expect(exported.planImports).toHaveLength(1);

    const dst = await newUser();
    const r = await a.inject({ method: 'POST', url: '/v1/me/restore', headers: auth(dst), payload: exported });
    expect(r.statusCode).toBe(200);
    expect(r.json()).toMatchObject({ plans: 1, completions: 1, measurements: 1, sleepSegments: 1 });
    const plans = (await a.inject({ method: 'GET', url: '/v1/plans', headers: auth(dst) })).json().plans;
    expect(plans).toHaveLength(1);
    const done = await pool.query(`select e.note from completion_events e where e.user_id=$1`, [dst.userId]);
    expect(done.rows[0].note).toBe('yaxshi');

    // Ma'lumoti bor hisobga qayta tiklash rad etiladi (rejalar ikkilanmaydi).
    const again = await a.inject({ method: 'POST', url: '/v1/me/restore', headers: auth(dst), payload: exported });
    expect(again.statusCode).toBe(409);
    expect((await a.inject({ method: 'GET', url: '/v1/plans', headers: auth(dst) })).json().plans).toHaveLength(1);
    // Buzilgan qatorlar 500 bermaydi — sanab o'tkaziladi.
    const third = await newUser();
    const broken = await a.inject({
      method: 'POST', url: '/v1/me/restore', headers: auth(third),
      payload: { ...exported, measurements: [...exported.measurements, { metric: 'x' }] },
    });
    expect(broken.statusCode).toBe(200);
    expect(broken.json().skippedRows).toBe(1);
  });
});
