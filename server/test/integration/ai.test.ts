import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp, shareAllWithAi } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import { AiUnavailableError, type AiProvider, type AiRequest, type AiResult } from '../../src/ai/provider.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

function fakeProvider(handler: (req: AiRequest) => Partial<AiResult> | Promise<Partial<AiResult>>): AiProvider {
  return {
    name: 'fake', model: 'fake-1', isReal: false,
    async complete(req) {
      const r = await handler(req);
      return { usage: { inputTokens: 1, outputTokens: 1 }, provider: 'fake', model: 'fake-1', ...r };
    },
  };
}

describe('ichki AI', () => {
  it('provayder xatosi 503 beradi va foydalanuvchi matni saqlanadi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    setAiProvider(fakeProvider(() => { throw new AiUnavailableError('provayder javob bermadi'); }));

    const res = await a.inject({
      method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'Ertaga 15 daqiqa vaqtim bor' },
    });
    expect(res.statusCode).toBe(503);
    const msgs = await a.inject({ method: 'GET', url: '/v1/ai/messages', headers: auth(u) });
    expect(msgs.json().messages.at(-1).content).toBe('Ertaga 15 daqiqa vaqtim bor');
  });

  it('sxemaga mos kelmagan javob rejani o‘zgartirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    setAiProvider(fakeProvider(() => ({ json: { nonsense: true } })));
    const res = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(res.statusCode).toBe(400);
    expect(res.json().error).toBe('invalid_input');
  });

  it('AI taklifi darhol qo‘llanmaydi, ko‘rib chiqishga tushadi', async () => {
    const a = await testApp();
    const u = await newUser();
    await shareAllWithAi(u);
    const { planId, planVersionId } = await importSampleJson(u);
    setAiProvider(fakeProvider(() => ({
      json: {
        reply: 'Bugun vaqtingiz kam, yengilroq variant taklif qilaman.',
        proposal: {
          title: 'Mashqni qisqartirish', summary: '20 daqiqa o‘rniga 10 daqiqa',
          rationale: 'Bugun vaqt kam', assumptions: ['Ertaga odatdagi reja'],
          scope: 'today', ops: [{ op: 'update_action', stableKey: 'ertalabki-kuch-mashqi', fields: { durationMin: 10 } }],
          unverifiedClaims: [{ claim: 'Qisqa mashq ham foydali', reason: 'Manba tekshirilmagan' }],
        },
      },
    })));
    const res = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: '15 daqiqa vaqtim bor' } });
    expect(res.statusCode).toBe(200);
    expect(res.json().proposal.status).toBe('pending');

    const plan = await a.inject({ method: 'GET', url: `/v1/plans/${planId}`, headers: auth(u) });
    expect(plan.json().plan.current_version_id).toBe(planVersionId);

    const detail = await a.inject({ method: 'GET', url: `/v1/proposals/${res.json().proposal.id}`, headers: auth(u) });
    expect(detail.json().proposal.unverified_claims).toHaveLength(1);
    expect(detail.json().canAccept).toBe(true);
  });

  it('domen qoidasini buzgan AI taklifi rad etiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    setAiProvider(fakeProvider(() => ({
      json: { reply: 'ok', proposal: { title: 'X', summary: 'X', ops: [{ op: 'nuke_plan' }] } },
    })));
    const res = await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'test' } });
    expect(res.statusCode).toBe(200);
    expect(res.json().proposal).toBeNull();
    expect(res.json().proposalError).toMatch(/tekshiruvdan o‘tmadi/);
  });

  it('statistikani kod hisoblaydi — AI raqamni o‘zgartira olmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    // Mashq statistikasi AIga borishi uchun sog'liq ulashish ruxsati kerak.
    await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'health_records', granted: true } });
    const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
    const occ = today.json().occurrences[0];
    await a.inject({
      method: 'POST', url: '/v1/records/sync', headers: auth(u),
      payload: { completions: [{ clientEventId: 'evt-review-00001', occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
    });

    let sawStats = '';
    setAiProvider(fakeProvider((req) => {
      sawStats = req.messages.at(-1)!.content;
      return { json: { narrative: 'Hammasi a’lo, 99 ta mashq bajarildi!', suggestFollowUp: false } };
    }));
    const date = today.json().date as string;
    const review = await a.inject({
      method: 'POST', url: '/v1/ai/review', headers: auth(u), payload: { planId, periodFrom: date },
    });
    expect(review.statusCode).toBe(200);
    expect(sawStats).toContain('"done": 1');
    // AI matni saqlanadi, lekin raqamlar alohida, kod hisobidan keladi.
    expect(review.json().stats.counts.done).toBe(1);
    expect(review.json().narrative).toContain('99');
    expect(review.json().stats.counts.done).not.toBe(99);
  });

  it('AI ishlamasa ham haftalik statistika qaytadi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    setAiProvider(fakeProvider(() => { throw new AiUnavailableError('down'); }));
    const res = await a.inject({ method: 'POST', url: '/v1/ai/review', headers: auth(u), payload: { planId } });
    expect(res.statusCode).toBe(200);
    expect(res.json().aiAvailable).toBe(false);
    expect(res.json().stats).toBeTruthy();
  });

  it('AI kontekstiga faqat ulashishga ruxsat berilgan faktlar kiradi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    const ctx = await a.inject({ method: 'GET', url: '/v1/ai/context', headers: auth(u) });
    const fact = ctx.json().facts.find((f: { label: string }) => f.label === 'Jihoz');
    expect(fact.share_with_ai).toBe(true);

    await a.inject({
      method: 'PATCH', url: `/v1/ai/context/facts/${fact.id}`, headers: auth(u), payload: { shareWithAi: false },
    });
    let sent = '';
    setAiProvider(fakeProvider((req) => { sent = req.messages.at(-1)!.content; return { json: { reply: 'ok' } }; }));
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(sent).not.toContain('Gantel juftligi');
  });

  it('eskirgan ish jadvali kelajak taklifiga ta’sir qilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    await a.inject({
      method: 'POST', url: '/v1/ai/context/facts', headers: auth(u),
      payload: { category: 'schedule', label: 'Ish vaqti', value: '06:00-14:00 (eski)', validTo: '2020-01-01' },
    });
    let sent = '';
    setAiProvider(fakeProvider((req) => { sent = req.messages.at(-1)!.content; return { json: { reply: 'ok' } }; }));
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'kunimni mosla' } });
    expect(sent).not.toContain('06:00-14:00 (eski)');
  });
});

describe('namoz jadvali va vaqt mintaqasi', () => {
  it('sanali vaqt boshqa kunga ko‘chirilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    void planId;

    const sched = await a.inject({
      method: 'POST', url: '/v1/prayer/schedule', headers: auth(u),
      payload: { city: 'Toshkent', method: 'Namuna jadval', sourceTitle: 'Namuna taqvim' },
    });
    const scheduleId = sched.json().schedule.id;
    const days = [
      { on: '2026-09-22', fajr: '05:12', dhuhr: '12:30', asr: '16:10', maghrib: '18:35', isha: '19:50' },
      { on: '2026-09-23', fajr: '05:13', dhuhr: '12:30', asr: '16:09', maghrib: '18:33', isha: '19:48' },
    ];
    const w = await a.inject({ method: 'POST', url: '/v1/prayer/times', headers: auth(u), payload: { scheduleId, days } });
    expect(w.json().written).toBe(2);

    const times = await a.inject({ method: 'GET', url: '/v1/prayer/times?from=2026-09-20&to=2026-09-30', headers: auth(u) });
    expect(times.json().times).toHaveLength(2);
    // 24-sanaga hech narsa nusxalanmagan.
    expect(times.json().times.map((t: { on_date: string }) => String(t.on_date))).toEqual(['2026-09-22', '2026-09-23']);
  });

  it('jadval qo‘shilgandan keyin sanaga bog‘liq sessiya yaratiladi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    const before = await pool.query(
      `select count(*)::int as n from scheduled_occurrences where user_id=$1 and action_stable_key='bomdod-namozi'`, [u.userId]);
    expect(before.rows[0].n).toBe(0);

    const sched = await a.inject({
      method: 'POST', url: '/v1/prayer/schedule', headers: auth(u), payload: { city: 'Toshkent' },
    });
    const today = (await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) })).json().date as string;
    await a.inject({
      method: 'POST', url: '/v1/prayer/times', headers: auth(u),
      payload: { scheduleId: sched.json().schedule.id, days: [{ on: today, fajr: '05:12' }] },
    });
    // Jadval qo'shilgani sessiyani o'zi yaratmaydi; reja qayta generatsiya qilinganda yaratiladi.
    await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'Jadval qo‘shildi', ops: [{ op: 'update_action', stableKey: 'bomdod-namozi', fields: { purpose: 'Namoz' } }] },
    });
    const after = await pool.query(
      `select scheduled_date, scheduled_time from scheduled_occurrences where user_id=$1 and action_stable_key='bomdod-namozi'`, [u.userId]);
    expect(after.rows).toHaveLength(1);
    expect(String(after.rows[0].scheduled_time)).toMatch(/^05:12/);
  });

  it('boshqa vaqt mintaqasidagi hisob uchun bugun boshqacha', async () => {
    const a = await testApp();
    const tashkent = await newUser('Asia/Tashkent');
    const london = await newUser('Europe/London');
    const t1 = (await a.inject({ method: 'GET', url: '/v1/today', headers: auth(tashkent) })).json().date;
    const t2 = (await a.inject({ method: 'GET', url: '/v1/today', headers: auth(london) })).json().date;
    expect(typeof t1).toBe('string');
    expect(typeof t2).toBe('string');
    expect(Math.abs(Date.parse(t1) - Date.parse(t2))).toBeLessThanOrEqual(86400000);
  });
});

describe('ma’lumot ulashish ruxsatlari', () => {
  it('standart ruxsatlar hujjatlashtirilgan qiymatlarda', async () => {
    const a = await testApp();
    const u = await newUser();
    const r = await a.inject({ method: 'GET', url: '/v1/consents', headers: auth(u) });
    const map = Object.fromEntries((r.json().consents as Array<{ scope: string; granted: boolean }>)
      .map((c) => [c.scope, c.granted]));
    // `DEFAULT_CONSENTS` (src/ai/consent.ts) bilan bir xil bo'lishi kerak.
    // Sog'liq qaydlari, ma'naviy bo'lim va suhbat parchalari — faqat ochiq ruxsatdan keyin.
    expect(map).toEqual({ profile: true, health_records: false, spiritual: false, chat_excerpts: false });
  });

  it('ma’naviy bo‘lim ruxsatsiz AI kontekstiga kirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u); // namunada `bomdod-namozi` (spiritual) bor

    let sent = '';
    setAiProvider(fakeProvider((req) => { sent = req.messages.at(-1)!.content; return { json: { reply: 'ok' } }; }));
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(sent).not.toContain('bomdod-namozi');
    expect(sent).toContain('yashirilgan');

    // Foydalanuvchi ruxsat bergandan keyin ko'rinadi.
    await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'spiritual', granted: true } });
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(sent).toContain('bomdod-namozi');
  });

  it('profil ruxsati o‘chirilsa faktlar yuborilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'profile', granted: false } });

    let sent = '';
    setAiProvider(fakeProvider((req) => { sent = req.messages.at(-1)!.content; return { json: { reply: 'ok' } }; }));
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(sent).not.toContain('Gantel juftligi');
    expect(sent).toContain('profil faktlari');
  });

  it('sog‘liq toifasidagi fakt faqat ochiq ruxsatdan keyin yuboriladi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    await a.inject({
      method: 'POST', url: '/v1/ai/context/facts', headers: auth(u),
      payload: { category: 'health', label: 'Tizza', value: 'Chap tizzada og‘riq bor' },
    });

    let sent = '';
    setAiProvider(fakeProvider((req) => { sent = req.messages.at(-1)!.content; return { json: { reply: 'ok' } }; }));

    // Standart holatda (health_records=false) fakt yuborilmaydi.
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(sent).not.toContain('Chap tizzada');

    // Foydalanuvchi ochiq ruxsat bergach — yuboriladi.
    await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'health_records', granted: true } });
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(sent).toContain('Chap tizzada');
  });

});
