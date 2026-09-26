import { randomBytes, scrypt as _scrypt, timingSafeEqual, createHmac } from 'node:crypto';
import { promisify } from 'node:util';
import { config } from './config.js';

type ScryptParams = { N: number; r: number; p: number };
const scrypt = promisify(_scrypt) as (pw: string, s: Buffer, l: number, o: ScryptParams & { maxmem: number }) => Promise<Buffer>;

/** OWASP ekvivalenti (N=2^17,r=8,p=1 bilan teng kuch), xotira 32 MiB. */
const CURRENT: ScryptParams = { N: 2 ** 15, r: 8, p: 3 };
/** Parametrsiz eski format (`scrypt$salt$key`) Node standartlarida yozilgan. */
const LEGACY: ScryptParams = { N: 2 ** 14, r: 8, p: 1 };

function derive(password: string, salt: Buffer, o: ScryptParams) {
  return scrypt(password, salt, 64, { ...o, maxmem: 256 * o.N * o.r });
}

export async function hashPassword(password: string): Promise<string> {
  const salt = randomBytes(16);
  const key = await derive(password, salt, CURRENT);
  return `scrypt$ln=${Math.log2(CURRENT.N)},r=${CURRENT.r},p=${CURRENT.p}$${salt.toString('base64url')}$${key.toString('base64url')}`;
}

function parse(stored: string): { o: ScryptParams; salt: string; key: string } | null {
  const parts = stored.split('$');
  if (parts[0] !== 'scrypt') return null;
  if (parts.length === 3) return { o: LEGACY, salt: parts[1]!, key: parts[2]! };
  const m = /^ln=(\d+),r=(\d+),p=(\d+)$/.exec(parts[1] ?? '');
  if (parts.length !== 4 || !m) return null;
  return { o: { N: 2 ** Number(m[1]), r: Number(m[2]), p: Number(m[3]) }, salt: parts[2]!, key: parts[3]! };
}

export async function verifyPassword(password: string, stored: string): Promise<boolean> {
  const h = parse(stored);
  if (!h) return false;
  const key = await derive(password, Buffer.from(h.salt, 'base64url'), h.o);
  const expected = Buffer.from(h.key, 'base64url');
  return key.length === expected.length && timingSafeEqual(key, expected);
}

/** Eski parametrlar bilan yozilgan hash muvaffaqiyatli kirishda yangilanadi. */
export function needsRehash(stored: string): boolean {
  const h = parse(stored);
  return !h || h.o.N !== CURRENT.N || h.o.r !== CURRENT.r || h.o.p !== CURRENT.p;
}

/** Mavjud bo'lmagan hisob uchun ham bir xil vaqt sarflanadi (enumeratsiya timing'i). */
const DUMMY = hashPassword('dummy-password-for-timing');
export async function burnPasswordTime(password: string): Promise<void> {
  await verifyPassword(password, await DUMMY);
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
