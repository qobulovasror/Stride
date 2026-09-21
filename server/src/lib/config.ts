import 'dotenv/config';

function req(name: string, fallback?: string): string {
  const v = process.env[name] ?? fallback;
  if (v === undefined) throw new Error(`Missing env var: ${name}`);
  return v;
}

export const config = {
  env: process.env.NODE_ENV ?? 'development',
  port: Number(process.env.PORT ?? 8787),
  host: process.env.HOST ?? '0.0.0.0',
  publicUrl: process.env.PUBLIC_URL ?? `http://localhost:${process.env.PORT ?? 8787}`,
  databaseUrl: req('DATABASE_URL', 'postgres://localhost:5432/stride'),
  tokenPepper: req('TOKEN_PEPPER', 'dev-only-pepper-change-me'),
  ai: {
    /** `mock` hech qanday tarmoqqa chiqmaydi; testlar va demo uchun. */
    provider: (process.env.AI_PROVIDER ?? 'mock') as 'anthropic' | 'mock',
    model: process.env.AI_MODEL ?? '',
    apiKey: process.env.ANTHROPIC_API_KEY ?? '',
    maxOutputTokens: Number(process.env.AI_MAX_OUTPUT_TOKENS ?? 4096),
    dailyRequestLimit: Number(process.env.AI_DAILY_REQUEST_LIMIT ?? 60),
  },
  /** Namuna ma'lumot faqat shu bayroq bilan yaratiladi. */
  demoMode: process.env.DEMO_MODE === 'true',
} as const;

export type Config = typeof config;
