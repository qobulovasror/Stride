import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool, tx } from '../db/pool.js';
import { burnPasswordTime, hashPassword, newToken, tokenHash } from '../lib/crypto.js';
import { mailConfigured, sendMail } from '../lib/mailer.js';
import { randomInt, timingSafeEqual } from 'node:crypto';

/** O'qishga qulay, chalkash belgilarsiz (0/O, 1/I) 8 belgili kod. */
function resetCode(): string {
  const abc = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  return Array.from({ length: 8 }, () => abc[randomInt(abc.length)]).join('');
}
import { checkCredentials, loginError } from '../lib/login-guard.js';
import { isValidTimezone } from '../domain/dates.js';
import { config } from '../lib/config.js';
import { MOBILE_TOKEN_DAYS } from '../lib/auth.js';
import { PRIVACY_VERSION } from '../lib/privacy.js';
import { planImportsFor, restoreFromExport } from '../domain/restore.js';
import { DomainError, err } from '../domain/errors.js';
import { authHook, principal } from './util.js';
import { audit } from '../domain/proposal-service.js';
import { CONSENT_SCOPES, DEFAULT_CONSENTS } from '../ai/consent.js';

const timezone = z.string().min(1).max(64).refine(isValidTimezone, 'Noma’lum vaqt mintaqasi');

/** Kirish yo'llari uchun qattiqroq chegara (IP bo'yicha). */
export const authRateLimit = () => ({ rateLimit: { max: config.authRateLimit, timeWindow: '1 minute' } });


/** Ikkala tasdiq ham ochiq `true` bo'lishi shart — jimlik yoki oldindan belgilangan katak rozilik emas. */
const privacyConsent = z.object({
  privacyVersion: z.string().max(20),
  specialCategoryData: z.literal(true),
  ageOver16: z.literal(true),
});

/** Eski ilova eski siyosat matnini ko'rsatgan: unga rozilik joriy siyosatga rozilik emas. */
function assertCurrentPolicy(c: z.infer<typeof privacyConsent>) {
  if (c.privacyVersion !== PRIVACY_VERSION) {
    throw new DomainError('privacy_outdated', 'Maxfiylik siyosati yangilangan. Ilovani yangilab, qayta urinib ko‘ring.', 409);
  }
}

const credentials = z.object({
  email: z.email(),
  password: z.string().min(8).max(200),
  timezone: timezone.default('Asia/Tashkent'),
  displayName: z.string().max(100).optional(),
  consent: privacyConsent,
});

async function issueMobileToken(userId: string) {
  const token = newToken('stm');
  await pool.query(
    `insert into access_grants (user_id, kind, token_hash, scopes, label, expires_at)
     values ($1,'mobile',$2,$3,$4, now() + make_interval(days => $5))`,
    [userId, tokenHash(token), ['plan:read', 'plan:write', 'progress:read', 'record:write'], 'Mobil ilova', MOBILE_TOKEN_DAYS],
  );
  return token;
}

export async function authRoutes(app: FastifyInstance) {
  app.post('/v1/auth/register', { config: authRateLimit() }, async (req, reply) => {
    const body = credentials.parse(req.body);
    assertCurrentPolicy(body.consent);
    const exists = await pool.query('select 1 from users where lower(email)=lower($1) and deleted_at is null', [body.email]);
    if (exists.rowCount) throw err.conflict('Bu e-pochta bilan hisob mavjud');
    const userId = await tx(async (c) => {
      const r = await c.query(
        `insert into users (email, password_hash, display_name, timezone,
                            privacy_version, privacy_accepted_at, special_data_consent_at, age_confirmed_at)
         values ($1,$2,$3,$4,$5, now(), now(), now()) returning id`,
        [body.email, await hashPassword(body.password), body.displayName ?? null, body.timezone, PRIVACY_VERSION],
      );
      const id = r.rows[0].id as string;
      await c.query('insert into sync_state (user_id) values ($1)', [id]);
      for (const ch of ['daily_action', 'session', 'weekly_review']) {
        await c.query(
          `insert into reminder_settings (user_id, channel, enabled, quiet_from, quiet_to) values ($1,$2,$3,'22:30','07:00')`,
          [id, ch, ch !== 'weekly_review'],
        );
      }
      // Standart: faqat profil cheklovlari AIga boradi. Sog'liq qaydlari,
      // ma'naviy bo'lim va suhbat parchalari foydalanuvchi yoqmaguncha yuborilmaydi.
      for (const scope of CONSENT_SCOPES) {
        await c.query('insert into consents (user_id, scope, granted) values ($1,$2,$3)',
          [id, scope, DEFAULT_CONSENTS[scope]]);
      }
      return id;
    });
    return reply.status(201).send({ token: await issueMobileToken(userId), userId });
  });

  app.post('/v1/auth/login', { config: authRateLimit() }, async (req) => {
    const body = credentials.pick({ email: true, password: true }).parse(req.body);
    const r = await checkCredentials(body.email, body.password);
    if ('error' in r) throw loginError(r.error);
    return { token: await issueMobileToken(r.userId), userId: r.userId };
  });

  /**
   * Parolni unutish. Javob doim bir xil (202) — e-pochta ro'yxatda bormi, oshkor qilinmaydi.
   * Kod 8 belgili, 30 daqiqa amal qiladi, bazada faqat HMAC; 5 ta xato urinishdan keyin yaroqsiz.
   */
  app.post('/v1/auth/password/forgot', { config: authRateLimit() }, async (req, reply) => {
    const body = z.object({ email: z.email() }).parse(req.body);
    // Hisob qidirilishidan oldin: 503 hamma uchun bir xil bo'lsin.
    if (!mailConfigured()) throw new DomainError('mail_unavailable', 'Parolni tiklash hozircha mavjud emas.', 503);
    const u = await pool.query('select id, email from users where lower(email)=lower($1) and deleted_at is null', [body.email]);
    const user = u.rows[0];
    if (user) {
      await pool.query(`delete from password_resets where expires_at < now() - interval '1 day'`);
      // Bitta hisobga xat bombasi yo'q: daqiqasiga 1, soatiga 5 ta kod. Javob baribir bir xil.
      const recent = await pool.query(
        `select count(*) filter (where created_at > now() - interval '1 minute')::int as m,
                count(*)::int as h
           from password_resets where user_id=$1 and created_at > now() - interval '1 hour'`, [user.id],
      );
      if (recent.rows[0].m === 0 && recent.rows[0].h < 5) {
        const code = resetCode();
        await tx(async (c) => {
          // Yangi kod eskisini bekor qiladi — faqat oxirgi xatdagi kod ishlaydi.
          await c.query('update password_resets set used_at=now() where user_id=$1 and used_at is null', [user.id]);
          await c.query(
            `insert into password_resets (user_id, code_hash, expires_at) values ($1,$2, now() + interval '30 minutes')`,
            [user.id, tokenHash(`reset:${code}`)],
          );
          await audit(c, user.id, 'user', 'password.reset_requested', 'user', user.id, {});
        });
        // Javobdan keyin yuboriladi: SMTP vaqti javob vaqtiga ta'sir qilmaydi (timing orqali oshkor bo'lmaydi).
        void sendMail({
          to: user.email,
          subject: 'Stride: parolni tiklash kodi',
          text: `Parolni tiklash kodingiz: ${code}\n\nKod 30 daqiqa amal qiladi. Siz so'ramagan bo'lsangiz, bu xatni e'tiborsiz qoldiring.`,
        }).catch((e) => req.log.error({ err: (e as Error).message }, 'reset mail failed'));
      }
    } else {
      await burnPasswordTime(body.email);
    }
    return reply.status(202).send({ ok: true, message: 'Agar bu e-pochta ro‘yxatda bo‘lsa, kod yuborildi.' });
  });

  app.post('/v1/auth/password/reset', { config: authRateLimit() }, async (req) => {
    const body = z.object({
      email: z.email(), code: z.string().min(6).max(20), newPassword: z.string().min(8).max(200),
    }).parse(req.body);
    const invalid = () => new DomainError('invalid_reset_code', 'Kod noto‘g‘ri yoki eskirgan', 400);
    // Urinish tekshiruvdan OLDIN atomar band qilinadi: parallel so'rovlar 5 tadan ortiq taxmin qila olmaydi.
    const r = await pool.query(
      `update password_resets pr set attempts = attempts + 1
         from users u
        where u.id = pr.user_id and lower(u.email)=lower($1) and u.deleted_at is null
          and pr.used_at is null and pr.expires_at > now() and pr.attempts < 5
          and pr.id = (select id from password_resets where user_id = u.id and used_at is null
                        order by created_at desc limit 1)
        returning pr.id, pr.user_id, pr.code_hash`, [body.email],
    );
    const row = r.rows[0];
    if (!row) throw invalid();
    const given = Buffer.from(tokenHash(`reset:${body.code.trim().toUpperCase()}`));
    const want = Buffer.from(row.code_hash as string);
    if (given.length !== want.length || !timingSafeEqual(given, want)) throw invalid();
    await tx(async (c) => {
      // Ikki bir vaqtdagi to'g'ri so'rovdan faqat bittasi o'tadi.
      const claimed = await c.query('update password_resets set used_at=now() where id=$1 and used_at is null returning id', [row.id]);
      if (!claimed.rowCount) throw invalid();
      await c.query('update users set password_hash=$2, failed_logins=0, locked_until=null where id=$1',
        [row.user_id, await hashPassword(body.newPassword)]);
      // Eski parol bilan ochilgan barcha sessiya va AI ulanishlari yopiladi.
      await c.query('update access_grants set revoked_at=now() where user_id=$1 and revoked_at is null', [row.user_id]);
      await audit(c, row.user_id, 'user', 'password.reset', 'user', row.user_id, {});
    });
    return { ok: true };
  });

  app.register(async (scoped) => {
    scoped.addHook('preHandler', authHook);

    scoped.get('/v1/me', async (req) => {
      const p = principal(req);
      const r = await pool.query(
        `select id, email, display_name, timezone, locale, created_at, privacy_version, special_data_consent_at
           from users where id=$1`, [p.userId],
      );
      const s = await pool.query('select server_data_as_of, last_push_at from sync_state where user_id=$1', [p.userId]);
      const { privacy_version, special_data_consent_at, ...me } = r.rows[0];
      return {
        ...me, syncedAt: s.rows[0]?.server_data_as_of ?? null,
        privacyVersion: PRIVACY_VERSION,
        // Eski hisoblar yoki siyosat yangilangan: ilova rozilik oynasini ko'rsatadi.
        privacyConsentRequired: privacy_version !== PRIVACY_VERSION || !special_data_consent_at,
      };
    });

    scoped.patch('/v1/me', async (req) => {
      const p = principal(req);
      const body = z.object({ timezone: timezone.optional(), displayName: z.string().max(100).optional() }).parse(req.body);
      await pool.query('update users set timezone=coalesce($2,timezone), display_name=coalesce($3,display_name) where id=$1',
        [p.userId, body.timezone ?? null, body.displayName ?? null]);
      return { ok: true };
    });

    /** Mavjud hisob uchun rozilik (siyosat yangilanganda yoki migratsiyadan oldingi hisoblar). */
    scoped.post('/v1/me/privacy-consent', async (req) => {
      const p = principal(req);
      assertCurrentPolicy(privacyConsent.parse(req.body));
      await pool.query(
        `update users set privacy_version=$2, privacy_accepted_at=now(), special_data_consent_at=now(),
                age_confirmed_at=now() where id=$1`, [p.userId, PRIVACY_VERSION],
      );
      await audit(pool, p.userId, 'user', 'privacy.consent', 'user', p.userId, { version: PRIVACY_VERSION });
      return { ok: true };
    });

    scoped.post('/v1/auth/logout', async (req) => {
      const p = principal(req);
      await pool.query('update access_grants set revoked_at=now() where id=$1', [p.grantId]);
      return { ok: true };
    });

    /** Boshqa barcha qurilmalardagi sessiyalarni yopadi; joriy sessiya qoladi. */
    scoped.post('/v1/auth/logout-others', async (req) => {
      const p = principal(req);
      const r = await pool.query(
        `update access_grants set revoked_at=now()
          where user_id=$1 and kind='mobile' and id<>$2 and revoked_at is null`, [p.userId, p.grantId],
      );
      await audit(pool, p.userId, 'user', 'session.revoke_others', 'user', p.userId, { count: r.rowCount });
      return { ok: true, revoked: r.rowCount };
    });

    scoped.post('/v1/auth/password', { config: authRateLimit() }, async (req) => {
      const p = principal(req);
      const body = z.object({ currentPassword: z.string().max(200), newPassword: z.string().min(8).max(200) }).parse(req.body);
      const email = (await pool.query('select email from users where id=$1', [p.userId])).rows[0].email as string;
      const r = await checkCredentials(email, body.currentPassword);
      // 403 emas: mobil mijoz 401/403 ni sessiya tugagan deb tushunadi.
      if ('error' in r) {
        throw r.error === 'locked' ? loginError('locked') : new DomainError('invalid_credentials', 'Joriy parol noto‘g‘ri', 400);
      }
      await pool.query('update users set password_hash=$2 where id=$1', [p.userId, await hashPassword(body.newPassword)]);
      // Parol almashsa, boshqa qurilmalar va ulangan AI yordamchilari tokenlari ham yopiladi.
      await pool.query(
        `update access_grants set revoked_at=now()
          where user_id=$1 and id<>$2 and revoked_at is null`, [p.userId, p.grantId],
      );
      await audit(pool, p.userId, 'user', 'password.change', 'user', p.userId, {});
      return { ok: true };
    });

    /** Hisob va barcha ma'lumotni o'chirish (cascade). */
    scoped.delete('/v1/me', async (req) => {
      const p = principal(req);
      const body = z.object({ confirm: z.literal('DELETE') }).parse(req.body ?? {});
      void body;
      await audit(pool, p.userId, 'user', 'account.delete', 'user', p.userId, {});
      await pool.query('delete from users where id=$1', [p.userId]);
      return { ok: true };
    });

    /** Eksport: reja, manbalar, tarix, natijalar. Shaxsiy ma'lumotni o'z ichiga oladi. */
    scoped.get('/v1/me/export', async (req) => {
      const p = principal(req);
      const q = async (sql: string) => (await pool.query(sql, [p.userId])).rows;
      return {
        exportedAt: new Date().toISOString(),
        warning: 'Bu fayl shaxsiy ma’lumotlaringizni (sog‘liq qaydlari, ma’naviy amallar) o‘z ichiga oladi.',
        user: await q('select id, email, display_name, timezone, locale, created_at from users where id=$1'),
        goals: await q('select * from goals where user_id=$1'),
        plans: await q('select * from plans where user_id=$1'),
        planVersions: await q('select * from plan_versions where user_id=$1'),
        phases: await q('select * from phases where user_id=$1'),
        actions: await q('select * from action_definitions where user_id=$1'),
        occurrences: await q('select * from scheduled_occurrences where user_id=$1'),
        completions: await q('select * from completion_events where user_id=$1'),
        measurements: await q('select * from measurements where user_id=$1'),
        sleepSegments: await q('select * from sleep_segments where user_id=$1'),
        knowledge: await q('select * from knowledge_cards where user_id=$1'),
        sources: await q('select * from sources where user_id=$1'),
        evidenceClaims: await q('select * from evidence_claims where user_id=$1'),
        origins: await q('select * from origins where user_id=$1'),
        rawDocuments: await q('select id, content, mime, source_label, imported_at from raw_documents where user_id=$1'),
        profileFacts: await q('select * from profile_facts where user_id=$1'),
        proposals: await q('select * from change_proposals where user_id=$1'),
        prayerTimes: await q('select * from prayer_times where user_id=$1'),
        weeklyReviews: await q('select * from weekly_reviews where user_id=$1'),
        // Tiklash uchun: har reja import formatida (POST /v1/me/restore shu faylni qabul qiladi).
        planImports: await planImportsFor(p.userId),
      };
    });

    /** Eksport faylidan to'liq tiklash (rejalar, o'tgan sessiyalar, qaydlar, o'lchovlar, uyqu, faktlar). */
    scoped.post('/v1/me/restore', { bodyLimit: 20 * 1024 * 1024 }, async (req) => {
      const p = principal(req);
      return restoreFromExport({ userId: p.userId, timezone: p.timezone }, req.body);
    });
  });
}
