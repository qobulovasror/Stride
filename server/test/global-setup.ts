import './env.js';

export default async function setup() {
  const { pool } = await import('../src/db/pool.js');
  const { migrate } = await import('../src/db/migrate.js');
  await migrate(() => {});
  // Har to'liq yurishdan oldin toza holat.
  await pool.query('truncate users, oauth_clients restart identity cascade');
  await pool.end();
}
