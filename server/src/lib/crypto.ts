import { randomBytes, scrypt as _scrypt, timingSafeEqual, createHmac } from 'node:crypto';
import { promisify } from 'node:util';
import { config } from './config.js';

const scrypt = promisify(_scrypt) as (p: string, s: Buffer, l: number) => Promise<Buffer>;

export async function hashPassword(password: string): Promise<string> {
  const salt = randomBytes(16);
  const key = await scrypt(password, salt, 64);
  return `scrypt$${salt.toString('base64url')}$${key.toString('base64url')}`;
}

export async function verifyPassword(password: string, stored: string): Promise<boolean> {
  const [alg, s, k] = stored.split('$');
  if (alg !== 'scrypt' || !s || !k) return false;
  const key = await scrypt(password, Buffer.from(s, 'base64url'), 64);
  const expected = Buffer.from(k, 'base64url');
  return key.length === expected.length && timingSafeEqual(key, expected);
}

export function newToken(prefix: string): string {
  return `${prefix}_${randomBytes(32).toString('base64url')}`;
}

/** Tokenlar bazaga faqat HMAC ko'rinishida yoziladi. */
export function tokenHash(token: string): string {
  return createHmac('sha256', config.tokenPepper).update(token).digest('base64url');
}

export function sha256Hex(s: string): string {
  return createHmac('sha256', 'content').update(s).digest('hex');
}
