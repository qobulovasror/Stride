import 'dotenv/config';

function req(name: string, fallback?: string): string {
  const v = process.env[name] ?? fallback;
  if (v === undefined) throw new Error(`Missing env var: ${name}`);
  return v;
}

const env = process.env.NODE_ENV ?? 'development';

/** Productionda qotirilgan zaxira qiymat bilan ishga tushmaslik kerak. */
function secret(name: string, devFallback: string): string {
  const v = process.env[name];
  if (v) return v;
  if (env === 'production') throw new Error(`Missing env var: ${name} (production)`);
  return devFallback;
}

function list(v: string | undefined): string[] {
  return (v ?? '').split(',').map((s) => s.trim()).filter(Boolean);
}

/** `TRUST_PROXY`: bo'sh/false — proksiga ishonilmaydi; `true` yoki proksi IP/CIDR ro'yxati. */
function trustProxy(v: string | undefined): boolean | string[] {
  if (!v || v === 'false') return false;
  if (v === 'true') return true;
  return list(v);
}

function positiveInt(name: string, fallback: number): number {
  const raw = process.env[name];
  if (raw === undefined || raw === '') return fallback;
  const n = Number(raw);
  if (!Number.isInteger(n) || n <= 0) throw new Error(`${name} musbat butun son bo'lishi kerak: ${raw}`);
  return n;
}

export const config = {
  env,
  port: Number(process.env.PORT ?? 8787),
  host: process.env.HOST ?? '0.0.0.0',
  publicUrl: process.env.PUBLIC_URL ?? `http://localhost:${process.env.PORT ?? 8787}`,
  databaseUrl: req('DATABASE_URL', 'postgres://localhost:5432/stride'),
  tokenPepper: secret('TOKEN_PEPPER', 'dev-only-pepper-change-me'),
  /** Faqat ishonchli teskari proksi ortida yoqiladi; aks holda X-Forwarded-For soxtalashtiriladi. */
  trustProxy: trustProxy(process.env.TRUST_PROXY),
  /** Brauzerdan chaqirish uchun ruxsat etilgan manbalar; mobil ilova CORS talab qilmaydi. */
  corsOrigins: list(process.env.CORS_ORIGINS),
  /** Kirish, ro'yxat va OAuth yo'llari uchun IP bo'yicha daqiqalik chegara. */
  authRateLimit: positiveInt('AUTH_RATE_LIMIT', 10),
  ai: {
    /** `mock` hech qanday tarmoqqa chiqmaydi; testlar va demo uchun. */
    provider: (process.env.AI_PROVIDER ?? 'mock') as 'anthropic' | 'mock',
    model: process.env.AI_MODEL ?? '',
    apiKey: process.env.ANTHROPIC_API_KEY ?? '',
    maxOutputTokens: Number(process.env.AI_MAX_OUTPUT_TOKENS ?? 4096),
    dailyRequestLimit: Number(process.env.AI_DAILY_REQUEST_LIMIT ?? 60),
    /** So'rov sonidan tashqari xarajat chegarasi: foydalanuvchi va butun server bo'yicha kunlik token. */
    dailyTokenLimit: positiveInt('AI_DAILY_TOKEN_LIMIT', 300_000),
    globalDailyTokenLimit: positiveInt('AI_GLOBAL_DAILY_TOKEN_LIMIT', 5_000_000),
    /** AI orqali ajratiladigan import matnining eng katta hajmi (belgi). JSON importi AI siz. */
    maxImportChars: positiveInt('AI_MAX_IMPORT_CHARS', 60_000),
    timeoutMs: positiveInt('AI_TIMEOUT_MS', 60_000),
  },
  mail: {
    /** Masalan `smtps://user:pass@smtp.example.uz:465`. */
    smtpUrl: process.env.SMTP_URL ?? '',
    from: process.env.MAIL_FROM ?? 'Stride <no-reply@stride.local>',
  },
  /** Namuna ma'lumot faqat shu bayroq bilan yaratiladi. */
  demoMode: process.env.DEMO_MODE === 'true',
} as const;

export type Config = typeof config;

/** RFC 8707: bu server beradigan MCP tokenlarining yagona auditoriyasi. */
export const mcpResource = () => `${config.publicUrl}/mcp`;
