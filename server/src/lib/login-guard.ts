import { pool } from '../db/pool.js';
import { burnPasswordTime, hashPassword, needsRehash, verifyPassword } from './crypto.js';
import { DomainError } from '../domain/errors.js';

/** Bir qulf oynasida ko'pi bilan shuncha parol tekshiriladi. */
const MAX_FAILURES = 10;
const LOCK_MINUTES = 15;

export type LoginResult = { userId: string } | { error: 'invalid' | 'locked' };

/**
 * Kirish, OAuth rozilik va parol almashtirish uchun yagona tekshiruv.
 * Hisoblagich parol tekshiruvidan OLDIN atomar oshiriladi: parallel so'rovlar chegarani aylanib o'tmaydi.
 * Qulf muddati tugagach hisob noldan boshlanadi — bitta xato hisobni cheksiz qulflamaydi.
 */
export async function checkCredentials(email: string, password: string): Promise<LoginResult> {
  const r = await pool.query(
    `update users
        set failed_logins = case when locked_until is not null then 1 else failed_logins + 1 end,
            locked_until = null
      where lower(email)=lower($1) and deleted_at is null
        and (locked_until is null or locked_until <= now())
      returning id, password_hash, failed_logins`, [email],
  );
  const u = r.rows[0];
  if (!u) {
    await burnPasswordTime(password);
    const exists = await pool.query('select 1 from users where lower(email)=lower($1) and deleted_at is null', [email]);
    return { error: exists.rowCount ? 'locked' : 'invalid' };
  }
  const ok = (u.failed_logins as number) <= MAX_FAILURES && await verifyPassword(password, u.password_hash);
  if (!ok) {
    if ((u.failed_logins as number) >= MAX_FAILURES) {
      await pool.query(
        `update users set locked_until = now() + make_interval(mins => $2) where id = $1 and locked_until is null`,
        [u.id, LOCK_MINUTES],
      );
      if ((u.failed_logins as number) > MAX_FAILURES) return { error: 'locked' };
    }
    return { error: 'invalid' };
  }
  const rehash = needsRehash(u.password_hash) ? await hashPassword(password) : null;
  await pool.query(
    'update users set failed_logins = 0, locked_until = null, password_hash = coalesce($2, password_hash) where id = $1',
    [u.id, rehash],
  );
  return { userId: u.id };
}

export function loginError(e: 'invalid' | 'locked'): DomainError {
  return e === 'locked'
    ? new DomainError('account_locked', `Juda ko‘p noto‘g‘ri urinish. ${LOCK_MINUTES} daqiqadan keyin qayta urinib ko‘ring.`, 429)
    : new DomainError('forbidden', 'E-pochta yoki parol noto‘g‘ri', 403);
}
