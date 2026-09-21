import { afterAll, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import { todayIn } from '../../src/domain/dates.js';

afterAll(async () => { await closeApp(); await pool.end(); });
const TZ = 'Asia/Tashkent';

/**
 * R8 regressiyasi: serverda rejadan olib tashlangan sessiya uchun offline yozilgan
 * qayd butun navbatni to'sib qo'ymasligi kerak.
 */
describe('eskirgan sessiya uchun offline qayd', () => {
  it('rejadan olib tashlangan amal qaydi boshqa qaydlarni to‘smaydi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    const { planId } = await importSampleJson(u);
    const today = todayIn(TZ);

    const list = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const occs = list.json().occurrences as Array<{ id: string; action_stable_key: string }>;
    const doomed = occs.find((o) => o.action_stable_key === 'uyqu-tayyorgarligi')!;
    const other = occs.find((o) => o.action_stable_key !== 'uyqu-tayyorgarligi')!;

    // Telefon offline: ikkala sessiyaga ham qayd yozadi (hali yuborilmadi).
    // Shu orada boshqa qurilma amalni rejadan olib tashlaydi.
    const edit = await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'olib tashlash', ops: [{ op: 'remove_action', stableKey: 'uyqu-tayyorgarligi' }] },
    });
    expect(edit.statusCode).toBe(200);

    const sync = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: {
        completions: [
          { clientEventId: 'evt-stale-00001', occurrenceId: doomed.id, status: 'done', recordedAt: new Date().toISOString() },
          { clientEventId: 'evt-stale-00002', occurrenceId: other.id, status: 'done', recordedAt: new Date().toISOString() },
        ],
      },
    });
    expect(sync.statusCode).toBe(200);

    // Boshqa haqiqiy natija serverga yetib bordi.
    expect(sync.json().applied).toContain('evt-stale-00002');
    const events = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [u.userId]);
    expect(events.rows[0].n).toBe(2);

    // Eskirgan sessiya qaydi jim tashlanmadi — foydalanuvchiga ko'rinadigan holatga aylandi.
    const restored = await pool.query(
      'select archived_at, has_conflict, status from scheduled_occurrences where id=$1', [doomed.id],
    );
    expect(restored.rows[0].archived_at).toBeNull();
    expect(restored.rows[0].has_conflict).toBe(true);

    const view = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const back = (view.json().occurrences as Array<{ id: string }>).find((o) => o.id === doomed.id);
    expect(back).toBeTruthy();
  });

  it('butunlay noma’lum sessiya faqat o‘zi rad etiladi', async () => {
    const a = await testApp();
    const u = await newUser(TZ);
    await importSampleJson(u);
    const today = todayIn(TZ);
    const list = await a.inject({ method: 'GET', url: `/v1/today?date=${today}`, headers: auth(u) });
    const good = (list.json().occurrences as Array<{ id: string }>)[0]!;

    const res = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: {
        completions: [
          { clientEventId: 'evt-unknown-0001', occurrenceId: '00000000-0000-0000-0000-000000000000', status: 'done', recordedAt: new Date().toISOString() },
          { clientEventId: 'evt-known-00001', occurrenceId: good.id, status: 'done', recordedAt: new Date().toISOString() },
        ],
      },
    });
    expect(res.statusCode).toBe(200);
    expect(res.json().applied).toContain('evt-known-00001');
    expect(res.json().rejected.map((r: { clientEventId: string }) => r.clientEventId)).toEqual(['evt-unknown-0001']);
  });

  it('boshqa hisobning sessiyasi ham faqat rad etiladi, sirni oshkor qilmaydi', async () => {
    const a = await testApp();
    const owner = await newUser(TZ);
    const stranger = await newUser(TZ);
    await importSampleJson(owner);
    const list = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(owner) });
    const occ = (list.json().occurrences as Array<{ id: string }>)[0]!;

    const res = await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(stranger),
      payload: { completions: [{ clientEventId: 'evt-x-0000001', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
    });
    expect(res.statusCode).toBe(200);
    expect(res.json().applied).toEqual([]);
    expect(res.json().rejected).toHaveLength(1);
    const n = await pool.query('select count(*)::int as n from completion_events where user_id=$1', [stranger.userId]);
    expect(n.rows[0].n).toBe(0);
  });
});
