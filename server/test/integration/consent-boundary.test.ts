import { afterAll, afterEach, describe, expect, it } from 'vitest';
import { auth, closeApp, newUser, pool, testApp } from '../helpers.js';
import { setAiProvider } from '../../src/ai/index.js';
import { DEFAULT_CONSENTS } from '../../src/ai/consent.js';
import type { AiProvider, AiRequest, AiResult } from '../../src/ai/provider.js';
import type { TestUser } from '../helpers.js';

afterEach(() => setAiProvider(null));
afterAll(async () => { await closeApp(); await pool.end(); });

function recorder() {
  const sent: string[] = [];
  const provider: AiProvider = {
    name: 'recorder', model: 'rec-1', isReal: false,
    async complete(req: AiRequest): Promise<AiResult> {
      sent.push(`${req.system}\n${req.messages.map((m) => m.content).join('\n')}`);
      return {
        json: req.jsonSchema?.name === 'weekly_review' ? { narrative: 'ok' } : { reply: 'ok' },
        usage: { inputTokens: 1, outputTokens: 1 }, provider: 'recorder', model: 'rec-1',
      };
    },
  };
  setAiProvider(provider);
  return { last: () => sent.at(-1) ?? '' };
}

/** S1: sog'liq qaydlari ulashish ruxsati sukut bo'yicha O'CHIQ bo'lishi kerak. */
describe('S1 — standart ruxsat siyosati', () => {
  it('health_records standart holatda o‘chiq', () => {
    expect(DEFAULT_CONSENTS.health_records).toBe(false);
    expect(DEFAULT_CONSENTS.spiritual).toBe(false);
    expect(DEFAULT_CONSENTS.chat_excerpts).toBe(false);
    expect(DEFAULT_CONSENTS.profile).toBe(true);
  });

  it('yangi hisobga ham shu qiymatlar yoziladi', async () => {
    const a = await testApp();
    const u = await newUser();
    const r = await a.inject({ method: 'GET', url: '/v1/consents', headers: auth(u) });
    const map = Object.fromEntries((r.json().consents as Array<{ scope: string; granted: boolean }>)
      .map((c) => [c.scope, c.granted]));
    expect(map).toEqual({ profile: true, health_records: false, spiritual: false, chat_excerpts: false });
  });

  it('yozuvi yo‘q doira ham true ga aylanmaydi', async () => {
    const u = await newUser();
    await pool.query('delete from consents where user_id=$1', [u.userId]);
    const { loadConsents } = await import('../../src/ai/consent.js');
    const c = await loadConsents(pool, u.userId);
    expect(c.health_records).toBe(false);
    expect(c.spiritual).toBe(false);
  });
});

/** S2: migratsiyadan oldingi chat xabarlari ruxsat bekor qilinganda qaytmasligi kerak. */
describe('S2 — eski chat tarixi', () => {
  /** `002` dan keyingi, `004` dan oldingi holat: bo'sh `context_scopes`. */
  async function legacyMessage(u: TestUser, content: string) {
    await pool.query(
      `insert into chat_messages (user_id, role, content, context_scopes) values ($1,'user',$2,'{}')`,
      [u.userId, content],
    );
  }

  /** `004` migratsiyasining aynan o'zi — upgrade yo'lini takrorlaydi. */
  async function applyLegacyMigration() {
    const { readFile } = await import('node:fs/promises');
    const sql = await readFile(new URL('../../migrations/004_legacy_chat_scopes.sql', import.meta.url), 'utf8');
    await pool.query(sql);
  }

  it('bo‘sh scope li eski xabar barcha ruxsatlar o‘chiq bo‘lsa kontekstga kirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await legacyMessage(u, 'MAXFIY-ESKI-UYQU-QAYDI');

    await applyLegacyMigration();

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).not.toContain('MAXFIY-ESKI-UYQU-QAYDI');
  });

  it('barcha mazmun doiralari yoqilganda eski tarix qaytadi', async () => {
    const a = await testApp();
    const u = await newUser();
    await legacyMessage(u, 'ESKI-XABAR-TOLIQ-RUXSAT');
    await applyLegacyMigration();

    for (const scope of ['profile', 'health_records', 'spiritual']) {
      await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope, granted: true } });
    }
    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).toContain('ESKI-XABAR-TOLIQ-RUXSAT');
  });
});

/** S3: yashirilgan sohaning bosqich nomlari va rad etish qoidalari ham chiqmasligi kerak. */
describe('S3 — bog‘liq metadata filtri', () => {
  async function planWithSpiritualPhase(u: TestUser) {
    const a = await testApp();
    const res = await a.inject({
      method: 'POST', url: '/v1/plans', headers: auth(u),
      payload: {
        goal: { title: 'Aralash reja', domain: 'other' },
        phases: [
          { stableKey: 'umumiy', title: 'UMUMIY-BOSQICH', horizon: 'near', status: 'confirmed' },
          { stableKey: 'maxfiy', title: 'MAXFIY-NAMOZ-BOSQICHI', horizon: 'near', status: 'confirmed' },
        ],
        actions: [
          {
            stableKey: 'ochiq-amal', phaseKey: 'umumiy', title: 'Ochiq amal', domain: 'other',
            scheduleRule: { kind: 'daily', time: '09:00' },
          },
          {
            stableKey: 'maxfiy-namoz', phaseKey: 'maxfiy', title: 'Maxfiy namoz', domain: 'spiritual',
            scheduleRule: { kind: 'daily', time: '05:00' },
          },
        ],
      },
    });
    expect(res.statusCode).toBe(201);
    return res.json() as { planId: string; versionId: string };
  }

  it('faqat yashirilgan amallarga tegishli bosqich promptga kirmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await planWithSpiritualPhase(u);

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).toContain('UMUMIY-BOSQICH');
    expect(rec.last()).not.toContain('MAXFIY-NAMOZ-BOSQICHI');
    expect(rec.last()).not.toContain('maxfiy-namoz');
  });

  it('rad etish qoidalari yashirilgan amal kalitini oshkor qilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await planWithSpiritualPhase(u);
    await pool.query(
      `insert into proposal_preferences (user_id, pattern_key, reason) values
        ($1,'update_action:maxfiy-namoz','x'), ($1,'update_action:ochiq-amal','y')`,
      [u.userId],
    );

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).toContain('update_action:ochiq-amal');
    expect(rec.last()).not.toContain('maxfiy-namoz');
  });

  it('ruxsat berilganda ikkalasi ham ko‘rinadi', async () => {
    const a = await testApp();
    const u = await newUser();
    await planWithSpiritualPhase(u);
    await a.inject({ method: 'PUT', url: '/v1/consents', headers: auth(u), payload: { scope: 'spiritual', granted: true } });

    const rec = recorder();
    await a.inject({ method: 'POST', url: '/v1/ai/chat', headers: auth(u), payload: { message: 'salom' } });
    expect(rec.last()).toContain('MAXFIY-NAMOZ-BOSQICHI');
    expect(rec.last()).toContain('maxfiy-namoz');
  });
});
