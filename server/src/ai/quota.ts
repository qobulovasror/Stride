import { tx, type Db } from '../db/pool.js';
import { config } from '../lib/config.js';
import { err } from '../domain/errors.js';

export type AiKind = 'chat' | 'review' | 'import';

/**
 * Kunlik AI so'rov chegarasi.
 *
 * Tartib: **rezervatsiya → provayder chaqiruvi → haqiqiy tokenlarni yozish.**
 * Chaqiruvdan keyin tekshirish pullik so'rovni to'xtatmaydi, shuning uchun
 * kvota tashqi chaqiruvdan OLDIN band qilinadi.
 *
 * Parallel so'rovlar uchun kunlik hisob foydalanuvchi + sana bo'yicha
 * advisory lock ostida o'qiladi va oshiriladi — ikki so'rov bir vaqtda
 * bir xil "qolgan" qiymatni ko'rmaydi.
 */
export async function reserveAiRequest(userId: string, kind: AiKind): Promise<{ released: boolean; release: () => Promise<void> }> {
  const today = new Date().toISOString().slice(0, 10);
  const limit = config.ai.dailyRequestLimit;

  const ok = await tx(async (c) => {
    await c.query('select pg_advisory_xact_lock(hashtext($1))', [`ai_quota:${userId}:${today}`]);
    const used = await c.query(
      `select coalesce(sum(request_count), 0)::int as n from ai_usage where user_id=$1 and on_date=$2`,
      [userId, today],
    );
    if ((used.rows[0].n as number) >= limit) return 'requests' as const;
    // Token budjeti: bitta katta so'rov ham xarajatni oshirmasligi uchun avvalgi sarf hisobga olinadi.
    const tokens = await c.query(
      `select coalesce(sum(tokens_in + tokens_out) filter (where user_id=$1), 0)::bigint as mine,
              coalesce(sum(tokens_in + tokens_out), 0)::bigint as total
         from ai_usage where on_date=$2`, [userId, today],
    );
    if (Number(tokens.rows[0].mine) >= config.ai.dailyTokenLimit) return 'tokens' as const;
    if (Number(tokens.rows[0].total) >= config.ai.globalDailyTokenLimit) return 'global' as const;
    await c.query(
      `insert into ai_usage (user_id, on_date, kind, request_count) values ($1,$2,$3,1)
       on conflict (user_id, on_date, kind) do update set request_count = ai_usage.request_count + 1`,
      [userId, today, kind],
    );
    return 'ok' as const;
  });

  if (ok !== 'ok') {
    const what = ok === 'requests' ? `so‘rov chegarasi (${limit})` : ok === 'tokens' ? 'token budjeti' : 'serverning umumiy AI budjeti';
    throw err.conflict(
      `Kunlik AI ${what} tugadi. Ertaga yangilanadi; reja va qaydlar AI-siz ishlaydi.`,
      { limit, reason: ok },
    );
  }

  let released = false;
  return {
    released: false,
    /** Provayderga umuman chiqilmagan bo'lsa (tarmoq xatosi) rezervatsiya qaytariladi. */
    release: async () => {
      if (released) return;
      released = true;
      await tx(async (c) => {
        await c.query('select pg_advisory_xact_lock(hashtext($1))', [`ai_quota:${userId}:${today}`]);
        await c.query(
          `update ai_usage set request_count = greatest(0, request_count - 1)
            where user_id=$1 and on_date=$2 and kind=$3`,
          [userId, today, kind],
        );
      }).catch(() => {});
    },
  };
}

/** Provayder javobidan keyin haqiqiy token hisobini yozadi. */
export async function recordAiTokens(
  db: Db, userId: string, kind: AiKind, usage: { inputTokens: number; outputTokens: number },
): Promise<void> {
  const today = new Date().toISOString().slice(0, 10);
  await db.query(
    `update ai_usage set tokens_in = tokens_in + $4, tokens_out = tokens_out + $5
      where user_id=$1 and on_date=$2 and kind=$3`,
    [userId, today, kind, usage.inputTokens, usage.outputTokens],
  );
}
