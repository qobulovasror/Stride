import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { auth, closeApp, newUser, pool, testApp } from '../helpers.js';
import { testOutbox } from '../../src/lib/mailer.js';

afterAll(async () => { await closeApp(); await pool.end(); });
beforeEach(() => { testOutbox.length = 0; });

const codeFor = (email: string) => {
  const m = [...testOutbox].reverse().find((x) => x.to === email);
  return /kodingiz: ([A-Z0-9]{8})/.exec(m?.text ?? '')?.[1];
};

describe('parolni tiklash', () => {
  it('mavjud va mavjud bo‘lmagan e-pochta uchun bir xil javob; kod faqat egasiga', async () => {
    const a = await testApp();
    const u = await newUser();
    const yes = await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    const no = await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: 'yoq-hisob@example.com' } });
    expect(yes.statusCode).toBe(202);
    expect(no.statusCode).toBe(202);
    expect(yes.json()).toEqual(no.json());
    expect(codeFor(u.email)).toMatch(/^[A-Z0-9]{8}$/);
    expect(codeFor('yoq-hisob@example.com')).toBeUndefined();
    const stored = await pool.query('select code_hash from password_resets where user_id=$1', [u.userId]);
    expect(stored.rows[0].code_hash).not.toContain(codeFor(u.email)!);
  });

  it('to‘g‘ri kod parolni almashtiradi, sessiyalarni yopadi, kod qayta ishlamaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    const code = codeFor(u.email)!;
    const r = await a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code: code.toLowerCase(), newPassword: 'yangi-parol-9' } });
    expect(r.statusCode).toBe(200);
    expect((await a.inject({ method: 'GET', url: '/v1/me', headers: auth(u) })).statusCode).toBe(401);
    expect((await a.inject({ method: 'POST', url: '/v1/auth/login', payload: { email: u.email, password: 'yangi-parol-9' } })).statusCode).toBe(200);
    const again = await a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code, newPassword: 'boshqa-parol-9' } });
    expect(again.statusCode).toBe(400);
  });

  it('5 ta xato urinishdan keyin kod yaroqsiz; muddati o‘tgan kod ishlamaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    const code = codeFor(u.email)!;
    for (let i = 0; i < 5; i++) {
      await a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code: 'XXXXXXXX', newPassword: 'yangi-parol-9' } });
    }
    const late = await a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code, newPassword: 'yangi-parol-9' } });
    expect(late.statusCode).toBe(400);

    // Daqiqalik chegara: test uchun oldingi kod vaqtini orqaga suramiz.
    await pool.query(`update password_resets set created_at = now() - interval '2 minutes' where user_id=$1`, [u.userId]);
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    const fresh = codeFor(u.email)!;
    await pool.query(`update password_resets set expires_at = now() - interval '1 second' where user_id=$1`, [u.userId]);
    const expired = await a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code: fresh, newPassword: 'yangi-parol-9' } });
    expect(expired.statusCode).toBe(400);
  });

  it('yangi kod eskisini bekor qiladi; bir hisobga daqiqasiga bittadan ko‘p xat yuborilmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    const first = codeFor(u.email)!;
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    expect(testOutbox.filter((m) => m.to === u.email)).toHaveLength(1);
    await pool.query(`update password_resets set created_at = now() - interval '2 minutes' where user_id=$1`, [u.userId]);
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    const second = codeFor(u.email)!;
    expect(second).not.toBe(first);
    const old = await a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code: first, newPassword: 'yangi-parol-9' } });
    expect(old.statusCode).toBe(400);
  });

  it('parallel xato urinishlar 5 tadan oshmaydi', async () => {
    const a = await testApp();
    const u = await newUser();
    await a.inject({ method: 'POST', url: '/v1/auth/password/forgot', payload: { email: u.email } });
    await Promise.all(Array.from({ length: 12 }, () =>
      a.inject({ method: 'POST', url: '/v1/auth/password/reset', payload: { email: u.email, code: 'XXXXXXXX', newPassword: 'yangi-parol-9' } })));
    const r = await pool.query('select attempts from password_resets where user_id=$1', [u.userId]);
    expect(r.rows[0].attempts).toBe(5);
  });
});
