import './env.js';
import { randomUUID } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { buildApp } from '../src/app.js';
import { pool } from '../src/db/pool.js';

export { pool };

let app: FastifyInstance | null = null;

export async function testApp(): Promise<FastifyInstance> {
  if (!app) {
    app = await buildApp();
    await app.ready();
  }
  return app;
}

export async function closeApp() {
  if (app) { await app.close(); app = null; }
}

export interface TestUser { token: string; userId: string; email: string }

export async function newUser(timezone = 'Asia/Tashkent'): Promise<TestUser> {
  const a = await testApp();
  const email = `t-${randomUUID()}@example.com`;
  const res = await a.inject({
    method: 'POST', url: '/v1/auth/register',
    payload: { email, password: 'parol12345', timezone },
  });
  if (res.statusCode !== 201) throw new Error(`register failed: ${res.body}`);
  const body = res.json();
  return { token: body.token, userId: body.userId, email };
}

export function auth(u: TestUser) {
  return { authorization: `Bearer ${u.token}` };
}

export async function importSampleJson(u: TestUser, overrides: Record<string, unknown> = {}) {
  const a = await testApp();
  const { readFile } = await import('node:fs/promises');
  const raw = await readFile(new URL('../../samples/namuna-reja.json', import.meta.url), 'utf8');
  const doc = { ...JSON.parse(raw), ...overrides };
  const content = JSON.stringify(doc);
  const start = await a.inject({
    method: 'POST', url: '/v1/imports', headers: auth(u),
    payload: { content, mime: 'application/json', sourceLabel: 'test' },
  });
  const importId = start.json().importId as string;
  const act = await a.inject({
    method: 'POST', url: `/v1/imports/${importId}/activate`, headers: auth(u), payload: {},
  });
  if (act.statusCode >= 400) throw new Error(`activate failed: ${act.body}`);
  return { importId, content, ...act.json() as { planId: string; planVersionId: string; goalId: string } };
}
