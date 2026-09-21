import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { auth, closeApp, importSampleJson, newUser, pool, testApp } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import { todayIn, weekStart } from '../../src/domain/dates.js';
import type { AiProvider, AiRequest, AiResult } from '../../src/ai/provider.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

/** Provayderga ketgan HAQIQIY payloadni yozib oladi. */
function recorder() {
  const sent: string[] = [];
  const provider: AiProvider = {
    name: 'recorder', model: 'rec-1', isReal: false,
    async complete(req: AiRequest): Promise<AiResult> {
      sent.push(`${req.system}\n${req.messages.map((m) => m.content).join('\n')}`);
      return {
        json: req.jsonSchema?.name === 'weekly_review'
          ? { narrative: 'ok', suggestFollowUp: false }
          : { reply: 'ok' },
        usage: { inputTokens: 1, outputTokens: 1 }, provider: 'recorder', model: 'rec-1',
      };
    },
  };
  setAiProvider(provider);
  return { sent, last: () => sent.at(-1) ?? '' };
}

async function setConsent(u: Awaited<ReturnType<typeof newUser>>, scope: string, granted: boolean) {
  const a = await testApp();
  await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope, granted } });
}

/**
 * Namuna rejada mashq faqat Du/Chor/Ju kunlari. Testlar bugungi sessiyani yozgani uchun
 * jadvalni kunlik qilamiz — aks holda natija kalendar kuniga bog'liq bo'lib qoladi.
 */
async function importWithDailyExercise(u: Awaited<ReturnType<typeof newUser>>) {
  const { readFile } = await import('node:fs/promises');
  const raw = await readFile(new URL('../../../samples/namuna-reja.json', import.meta.url), 'utf8');
  const doc = JSON.parse(raw) as { actions: Array<Record<string, unknown>> };
  const actions = doc.actions.map((a) =>
    a.stableKey === 'ertalabki-kuch-mashqi'
      ? { ...a, scheduleRule: { kind: 'daily', time: '07:00', windowMin: 60 } }
      : a);
  return importSampleJson(u, { actions });
}

async function recordFirstOccurrence(u: Awaited<ReturnType<typeof newUser>>, key: string) {
  const a = await testApp();
  const today = await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) });
  const occ = (today.json().occurrences as Array<{ id: string; action_stable_key: string }>)
    .find((o) => o.action_stable_key === key);
  if (!occ) throw new Error(`occurrence topilmadi: ${key}`);
  await a.inject({
    method: 'POST', url: '/v1/records/sync', headers: auth(u),
    payload: { completions: [{ clientEventId: `evt-${key}-0001`, occurrenceId: occ.id, status: 'done', recordedAt: new Date().toISOString() }] },
  });
}

describe('R2 — ulashish ruxsatlari barcha AI yuborish yo‘llarida', () => {
  it('health_records o‘chiq bo‘lsa mashq/uyqu statistikasi chatga kirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importWithDailyExercise(u);
    await setConsent(u, 'health_records', false);
    await recordFirstOccurrence(u, 'ertalabki-kuch-mashqi');

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).not.toContain('ertalabki-kuch-mashqi');
    expect(rec.last()).not.toContain('uyqu-tayyorgarligi');
    expect(rec.last()).toContain('yashirilgan');
  });

  it('health_records yoqilsa mashq statistikasi kiradi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importWithDailyExercise(u);
    await setConsent(u, 'health_records', true);
    await recordFirstOccurrence(u, 'ertalabki-kuch-mashqi');

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).toContain('ertalabki-kuch-mashqi');
  });

  it('haftalik sharh ham ruxsatlarni hurmat qiladi (spiritual)', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importSampleJson(u);
    await setConsent(u, 'spiritual', false);

    // Ma'naviy amalga sessiya bo'lishi uchun namoz jadvali qo'shamiz.
    const sched = await a.inject({ method: 'POST', url: '/v1/prayer/schedule', headers: auth(u), payload: { city: 'Toshkent' } });
    const today = (await a.inject({ method: 'GET', url: '/v1/today', headers: auth(u) })).json().date as string;
    await a.inject({
      method: 'POST', url: '/v1/prayer/times', headers: auth(u),
      payload: { scheduleId: sched.json().schedule.id, days: [{ on: today, fajr: '05:12' }] },
    });
    await a.inject({
      method: 'POST', url: `/v1/plans/${planId}/edit`, headers: auth(u),
      payload: { reason: 'jadval', ops: [{ op: 'update_action', stableKey: 'bomdod-namozi', fields: { purpose: 'Namoz' } }] },
    });

    const rec = recorder();
    const res = await a.inject({ method: 'POST', url: '/v1/ai/review', headers: auth(u), payload: { planId, periodFrom: weekStart(todayIn('Asia/Tashkent')) } });
    expect(res.statusCode).toBe(200);
    expect(rec.last()).not.toContain('bomdod-namozi');
  });

  it('haftalik sharh health_records o‘chiq bo‘lsa mashq kalitlarini yubormaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importWithDailyExercise(u);
    await setConsent(u, 'health_records', false);
    await recordFirstOccurrence(u, 'ertalabki-kuch-mashqi');

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/review', headers: auth(u), payload: { planId, periodFrom: weekStart(todayIn('Asia/Tashkent')) } });
    expect(rec.last()).not.toContain('ertalabki-kuch-mashqi');
  });

  it('foydalanuvchiga ko‘rsatiladigan statistika to‘liq qoladi', async () => {
    const a = await testApp();
    const u = await newUser();
    const { planId } = await importWithDailyExercise(u);
    await setConsent(u, 'health_records', false);
    await recordFirstOccurrence(u, 'ertalabki-kuch-mashqi');

    // Ruxsat AIga yuborishni cheklaydi, foydalanuvchining o'z ekranini emas.
    const stats = await a.inject({ method: 'GET', url: '/v1/stats/summary', headers: auth(u) });
    expect(stats.json().summary.counts.done).toBeGreaterThanOrEqual(1);

    const rec = recorder();
    const review = await a.inject({ method: 'POST', url: '/v1/ai/review', headers: auth(u), payload: { planId, periodFrom: weekStart(todayIn('Asia/Tashkent')) } });
    expect(review.json().stats.counts.done).toBeGreaterThanOrEqual(1);
    expect(rec.last()).not.toContain('ertalabki-kuch-mashqi');
  });

  it('ruxsat bekor qilingandan keyin eski chat tarixi qayta yuborilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await importSampleJson(u);
    await setConsent(u, 'spiritual', true);

    const rec = recorder();
    await a.inject({
      method: 'POST', url: '/v1/ai/chat', headers: auth(u),
      payload: { message: 'Bomdod namozi haqida: bomdod-namozi amalini qanday bajaray?' },
    });
    expect(rec.last()).toContain('bomdod-namozi');

    await setConsent(u, 'spiritual', false);
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).not.toContain('bomdod-namozi');
  });
});
