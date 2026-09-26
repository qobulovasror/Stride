import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { pool } from '../db/pool.js';
import { authHook, principal } from './util.js';
import { isoDate, hhmm } from '../domain/types.js';
import { err } from '../domain/errors.js';
import { audit } from '../domain/proposal-service.js';
import { CONSENT_SCOPES } from '../ai/consent.js';
import { prayerOrderOk } from '../domain/prayer.js';

export async function settingsRoutes(app: FastifyInstance) {
  app.addHook('preHandler', authHook);

  app.get('/v1/settings/reminders', async (req) => {
    const p = principal(req);
    const r = await pool.query('select channel, enabled, quiet_from, quiet_to, lead_min from reminder_settings where user_id=$1', [p.userId]);
    return { reminders: r.rows };
  });

  app.put('/v1/settings/reminders', async (req) => {
    const p = principal(req);
    const body = z.object({
      channel: z.enum(['daily_action', 'session', 'weekly_review']),
      enabled: z.boolean(),
      quietFrom: hhmm.nullish(), quietTo: hhmm.nullish(),
      leadMin: z.number().int().min(0).max(240).default(10),
    }).parse(req.body);
    const r = await pool.query(
      `insert into reminder_settings (user_id, channel, enabled, quiet_from, quiet_to, lead_min)
       values ($1,$2,$3,$4,$5,$6)
       on conflict (user_id, channel) do update set enabled=excluded.enabled, quiet_from=excluded.quiet_from,
         quiet_to=excluded.quiet_to, lead_min=excluded.lead_min, updated_at=now() returning *`,
      [p.userId, body.channel, body.enabled, body.quietFrom ?? null, body.quietTo ?? null, body.leadMin],
    );
    return { reminder: r.rows[0] };
  });

  app.get('/v1/consents', async (req) => {
    const p = principal(req);
    const r = await pool.query('select scope, granted, updated_at from consents where user_id=$1 order by scope', [p.userId]);
    return { consents: r.rows };
  });

  app.put('/v1/consents', async (req) => {
    const p = principal(req);
    const body = z.object({ scope: z.enum(CONSENT_SCOPES), granted: z.boolean() }).parse(req.body);
    await pool.query(
      `insert into consents (user_id, scope, granted) values ($1,$2,$3)
       on conflict (user_id, scope) do update set granted=excluded.granted, updated_at=now()`,
      [p.userId, body.scope, body.granted],
    );
    await audit(pool, p.userId, 'user', 'consent.update', 'consent', body.scope, { granted: body.granted });
    return { ok: true };
  });

  /** Ulangan AI yordamchilari (MCP mijozlari). */
  app.get('/v1/connections', async (req) => {
    const p = principal(req);
    const r = await pool.query(
      `select g.id, g.client_id, c.name as client_name, g.scopes, g.label, g.issued_at, g.last_used_at, g.revoked_at
         from access_grants g left join oauth_clients c on c.id = g.client_id
        where g.user_id=$1 and g.kind='mcp' order by g.issued_at desc`, [p.userId],
    );
    return { connections: r.rows };
  });

  app.delete('/v1/connections/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `update access_grants set revoked_at=now() where id=$1 and user_id=$2 and kind='mcp' and revoked_at is null returning id`,
      [id, p.userId],
    );
    if (!r.rows[0]) throw err.notFound('Ulanish');
    await audit(pool, p.userId, 'user', 'connection.revoke', 'access_grant', id, {});
    return { ok: true };
  });

  app.get('/v1/sources', async (req) => {
    const p = principal(req);
    const r = await pool.query(
      `select s.*, (select count(*)::int from evidence_claims e where e.source_id = s.id) as claim_count
         from sources s where s.user_id=$1 order by s.updated_at desc`, [p.userId],
    );
    return { sources: r.rows };
  });

  /** Manba eskirsa, unga bog'langan tavsiyalarni topish uchun holat qo'lda belgilanadi. */
  app.patch('/v1/sources/:id', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const body = z.object({
      status: z.enum(['active', 'unverified', 'outdated']).optional(),
      checkedOn: isoDate.optional(), summary: z.string().max(2000).optional(),
    }).parse(req.body);
    const r = await pool.query(
      `update sources set status=coalesce($3,status), checked_on=coalesce($4,checked_on),
              summary=coalesce($5,summary), updated_at=now() where id=$1 and user_id=$2 returning *`,
      [id, p.userId, body.status ?? null, body.checkedOn ?? null, body.summary ?? null],
    );
    if (!r.rows[0]) throw err.notFound('Manba');
    return { source: r.rows[0] };
  });

  /** Eskirgan manbaga bog'langan amallar: avtomatik almashtirilmaydi, ro'yxat ko'rsatiladi. */
  app.get('/v1/sources/:id/affected', async (req) => {
    const p = principal(req);
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const r = await pool.query(
      `select distinct a.stable_key, a.title, pl.id as plan_id, pl.title as plan_title
         from evidence_claims e
         join action_definitions a on e.id = any(a.evidence_claim_ids) and a.user_id = e.user_id
         join plan_versions v on v.id = a.plan_version_id
         join plans pl on pl.id = v.plan_id and pl.current_version_id = v.id and pl.user_id = e.user_id
        where e.source_id=$1 and e.user_id=$2`, [id, p.userId],
    );
    return { affectedActions: r.rows };
  });

  app.post('/v1/prayer/schedule', async (req, reply) => {
    const p = principal(req);
    const body = z.object({
      city: z.string().min(1).max(100), method: z.string().max(100).optional(),
      sourceTitle: z.string().max(200).optional(), sourceUrl: z.url().optional(),
    }).parse(req.body);
    let sourceId: string | null = null;
    if (body.sourceTitle) {
      const s = await pool.query(
        `insert into sources (user_id, title, url, status) values ($1,$2,$3,'unverified') returning id`,
        [p.userId, body.sourceTitle, body.sourceUrl ?? null],
      );
      sourceId = s.rows[0].id;
    }
    const r = await pool.query(
      'insert into prayer_schedules (user_id, source_id, city, method, timezone) values ($1,$2,$3,$4,$5) returning *',
      [p.userId, sourceId, body.city, body.method ?? null, p.timezone],
    );
    return reply.status(201).send({ schedule: r.rows[0] });
  });

  /** Sanali jadval importi. Har sana alohida yoziladi; bitta kun yilga ko'chirilmaydi. */
  app.post('/v1/prayer/times', async (req) => {
    const p = principal(req);
    const body = z.object({
      scheduleId: z.uuid(),
      days: z.array(z.object({
        on: isoDate, fajr: hhmm.optional(), sunrise: hhmm.optional(), dhuhr: hhmm.optional(),
        asr: hhmm.optional(), maghrib: hhmm.optional(), isha: hhmm.optional(),
      })).min(1).max(400),
      enteredBy: z.enum(['import', 'user']).default('import'),
    }).parse(req.body);
    const own = await pool.query('select id from prayer_schedules where id=$1 and user_id=$2', [body.scheduleId, p.userId]);
    if (!own.rows[0]) throw err.notFound('Jadval');
    // Kun ichida tartib: bomdod < quyosh < peshin < asr < shom < xufton. Xato jadval eslatmani noto'g'ri vaqtga qo'yadi.
    const bad = body.days.filter((d) => !prayerOrderOk(d)).map((d) => d.on);
    if (bad.length) throw err.invalid('Namoz vaqtlari tartibi noto‘g‘ri (bomdod < quyosh < peshin < asr < shom < xufton)', { dates: bad.slice(0, 20) });
    let written = 0;
    for (const d of body.days) {
      await pool.query(
        `insert into prayer_times (user_id, schedule_id, on_date, fajr, sunrise, dhuhr, asr, maghrib, isha, entered_by)
         values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
         on conflict (user_id, on_date) do update set schedule_id=excluded.schedule_id,
           -- Qo'lda tuzatishda faqat kiritilgan vaqtlar almashadi; import butun kunni yangilaydi.
           fajr=case when excluded.entered_by='user' then coalesce(excluded.fajr, prayer_times.fajr) else excluded.fajr end,
           sunrise=case when excluded.entered_by='user' then coalesce(excluded.sunrise, prayer_times.sunrise) else excluded.sunrise end,
           dhuhr=case when excluded.entered_by='user' then coalesce(excluded.dhuhr, prayer_times.dhuhr) else excluded.dhuhr end,
           asr=case when excluded.entered_by='user' then coalesce(excluded.asr, prayer_times.asr) else excluded.asr end,
           maghrib=case when excluded.entered_by='user' then coalesce(excluded.maghrib, prayer_times.maghrib) else excluded.maghrib end,
           isha=case when excluded.entered_by='user' then coalesce(excluded.isha, prayer_times.isha) else excluded.isha end,
           entered_by=excluded.entered_by`,
        [p.userId, body.scheduleId, d.on, d.fajr ?? null, d.sunrise ?? null, d.dhuhr ?? null, d.asr ?? null,
         d.maghrib ?? null, d.isha ?? null, body.enteredBy],
      );
      written++;
    }
    return { written };
  });

  app.get('/v1/prayer/times', async (req) => {
    const p = principal(req);
    const q = z.object({ from: isoDate, to: isoDate }).parse(req.query);
    const r = await pool.query(
      'select * from prayer_times where user_id=$1 and on_date between $2 and $3 order by on_date', [p.userId, q.from, q.to],
    );
    return { times: r.rows, timezone: p.timezone };
  });
}
