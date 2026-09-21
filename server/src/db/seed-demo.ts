/**
 * Namuna ma'lumot. FAQAT `DEMO_MODE=true` bilan ishlaydi.
 * Haqiqiy qaydlar bilan aralashmasligi uchun alohida hisob yaratadi.
 *
 * Ishga tushirish: `DEMO_MODE=true npm run seed:demo`
 */
import { readFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { config } from '../lib/config.js';
import { pool } from './pool.js';
import { hashPassword, newToken, tokenHash } from '../lib/crypto.js';
import { startImport, activateImport, activateDecisions } from '../ai/import-service.js';
import { CONSENT_SCOPES, DEFAULT_CONSENTS } from '../ai/consent.js';

const DEMO_EMAIL = 'demo@stride.local';
const DEMO_PASSWORD = 'demo-parol-12345';

async function main() {
  if (!config.demoMode) {
    console.error('Namuna ma’lumot faqat DEMO_MODE=true bilan yaratiladi.');
    process.exit(1);
  }

  await pool.query('delete from users where lower(email) = lower($1)', [DEMO_EMAIL]);
  const u = await pool.query(
    'insert into users (email, password_hash, display_name, timezone) values ($1,$2,$3,$4) returning id',
    [DEMO_EMAIL, await hashPassword(DEMO_PASSWORD), 'Demo', 'Asia/Tashkent'],
  );
  const userId = u.rows[0].id as string;
  await pool.query('insert into sync_state (user_id) values ($1)', [userId]);
  for (const ch of ['daily_action', 'session', 'weekly_review']) {
    await pool.query(
      `insert into reminder_settings (user_id, channel, enabled, quiet_from, quiet_to) values ($1,$2,$3,'22:30','07:00')`,
      [userId, ch, ch !== 'weekly_review'],
    );
  }
  for (const scope of CONSENT_SCOPES) {
    await pool.query('insert into consents (user_id, scope, granted) values ($1,$2,$3)', [userId, scope, DEFAULT_CONSENTS[scope]]);
  }

  const samplePath = join(dirname(fileURLToPath(import.meta.url)), '../../../samples/namuna-reja.json');
  const content = await readFile(samplePath, 'utf8');
  const imported = await startImport({ userId, content, mime: 'application/json', sourceLabel: 'Namuna reja (CC0)' });
  const activated = await activateImport({ userId, timezone: 'Asia/Tashkent' }, imported.importId, activateDecisions.parse({}));

  const token = newToken('stm');
  await pool.query(
    `insert into access_grants (user_id, kind, token_hash, scopes, label) values ($1,'mobile',$2,$3,'Demo seed')`,
    [userId, tokenHash(token), ['plan:read', 'plan:write', 'progress:read', 'record:write']],
  );

  console.log('Namuna hisob tayyor:');
  console.log(`  e-pochta: ${DEMO_EMAIL}`);
  console.log(`  parol:    ${DEMO_PASSWORD}`);
  console.log(`  reja:     ${activated.planId} (${activated.actions} ta amal)`);
  console.log(`  token:    ${token}`);
  console.log('\nBu namuna ma’lumot. Haqiqiy natijalaringiz bilan aralashtirmang.');
}

main()
  .then(() => pool.end())
  .catch(async (e) => {
    console.error(e);
    await pool.end();
    process.exit(1);
  });
