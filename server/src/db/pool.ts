import pg from 'pg';
import { config } from '../lib/config.js';

// numeric -> number (aks holda pg `numeric` ni string qaytaradi va statistika buziladi)
pg.types.setTypeParser(1700, (v) => Number(v));
// date -> 'YYYY-MM-DD' string (vaqt mintaqasi siljishining oldini oladi)
pg.types.setTypeParser(1082, (v) => v);

export const pool = new pg.Pool({
  connectionString: config.databaseUrl,
  max: 10,
  // Osilgan so'rov yoki ulanish butun serverni to'xtatib qo'ymasin.
  connectionTimeoutMillis: 5_000,
  idleTimeoutMillis: 30_000,
  statement_timeout: 15_000,
});

// Bo'sh turgan ulanishdagi xato (DB qayta ishga tushishi) jarayonni yiqitmaydi; pool yangisini ochadi.
pool.on('error', (e) => {
  console.error(JSON.stringify({ level: 'error', msg: 'pg idle client error', err: e.message }));
});

export type Db = pg.Pool | pg.PoolClient;

export async function tx<T>(fn: (c: pg.PoolClient) => Promise<T>): Promise<T> {
  const c = await pool.connect();
  try {
    await c.query('begin');
    const r = await fn(c);
    await c.query('commit');
    return r;
  } catch (e) {
    await c.query('rollback');
    throw e;
  } finally {
    c.release();
  }
}
