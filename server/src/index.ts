import { buildApp } from './app.js';
import { config } from './lib/config.js';
import { migrate } from './db/migrate.js';
import { pool } from './db/pool.js';

const app = await buildApp();
await migrate((m) => app.log.info(m));
await app.listen({ port: config.port, host: config.host });
app.log.info(`Stride server: ${config.publicUrl}`);

for (const sig of ['SIGINT', 'SIGTERM'] as const) {
  process.on(sig, async () => {
    await app.close();
    await pool.end();
    process.exit(0);
  });
}
