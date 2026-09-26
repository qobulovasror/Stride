/**
 * MCP serverini haqiqiy protokol mijozi bilan qo'lda tekshirish.
 * Ishga tushirish: server ishlab turganda `npm run mcp:smoke -- <email> <parol>`
 *
 * Oqim: dinamik ro'yxat -> OAuth rozilik (PKCE) -> token -> MCP ulanish -> vositalar.
 */
import { createHash, randomBytes } from 'node:crypto';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';

const base = process.env.PUBLIC_URL ?? 'http://localhost:8787';
const [email, password] = process.argv.slice(2) as [string | undefined, string | undefined];
if (!email || !password) {
  console.error('Foydalanish: npm run mcp:smoke -- <email> <parol>');
  process.exit(1);
}

const SCOPES = ['plan:read', 'progress:read', 'sources:read', 'proposal:write'];

async function main() {
  const reg = await fetch(`${base}/oauth/register`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ client_name: 'Stride smoke client', redirect_uris: ['http://127.0.0.1:9999/cb'] }),
  });
  const { client_id } = (await reg.json()) as { client_id: string };
  console.log('client_id:', client_id);

  const verifier = randomBytes(40).toString('base64url');
  const challenge = createHash('sha256').update(verifier).digest('base64url');

  // Rozilik sahifasidagi imzolangan maydonlar (exp, sig) forma bilan qaytariladi.
  const qs = new URLSearchParams({
    client_id, redirect_uri: 'http://127.0.0.1:9999/cb', code_challenge: challenge,
    code_challenge_method: 'S256', scope: SCOPES.join(' '),
  });
  const html = await (await fetch(`${base}/oauth/authorize?${qs}`)).text();
  const hidden = (n: string) => new RegExp(`name="${n}" value="([^"]*)"`).exec(html)?.[1] ?? '';
  const form = new URLSearchParams({
    client_id, redirect_uri: 'http://127.0.0.1:9999/cb', code_challenge: challenge,
    resource: hidden('resource'), exp: hidden('exp'), sig: hidden('sig'), email: email!, password: password!, decision: 'allow',
  });
  for (const s of SCOPES) form.append('scope', s);

  const decision = await fetch(`${base}/oauth/authorize/decision`, {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: form, redirect: 'manual',
  });
  if (decision.status !== 302) {
    console.error('Rozilik muvaffaqiyatsiz:', decision.status, await decision.text());
    process.exit(1);
  }
  const code = new URL(decision.headers.get('location')!).searchParams.get('code')!;

  const tok = await fetch(`${base}/oauth/token`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      grant_type: 'authorization_code', code, redirect_uri: 'http://127.0.0.1:9999/cb',
      client_id, code_verifier: verifier,
    }),
  });
  const { access_token, scope } = (await tok.json()) as { access_token: string; scope: string };
  console.log('scope:', scope);

  const client = new Client({ name: 'stride-smoke', version: '0.1.0' });
  await client.connect(new StreamableHTTPClientTransport(new URL(`${base}/mcp`), {
    requestInit: { headers: { authorization: `Bearer ${access_token}` } },
  }));

  const tools = await client.listTools();
  console.log('vositalar:', tools.tools.map((t) => t.name).join(', '));

  const plan = await client.callTool({ name: 'get_plan', arguments: {} });
  const planText = (plan as { content: Array<{ text: string }> }).content[0]!.text;
  const parsed = JSON.parse(planText);
  if (parsed.error) {
    console.log('get_plan:', parsed.error);
  } else {
    console.log(`get_plan: "${parsed.plan.title}", ${parsed.snapshot.actions.length} ta amal, `
      + `serverDataAsOf=${parsed.sync.serverDataAsOf}`);
  }

  const progress = await client.callTool({ name: 'get_progress_summary', arguments: {} });
  const p = JSON.parse((progress as { content: Array<{ text: string }> }).content[0]!.text);
  console.log('get_progress_summary:', JSON.stringify(p.summary?.counts ?? p.error));

  await client.close();
  console.log('\nOK — MCP protokoli, OAuth va vositalar ishladi.');
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
