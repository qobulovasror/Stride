import { config } from '../lib/config.js';
import { AnthropicProvider } from './anthropic.js';
import { MockProvider } from './mock.js';
import { AiUnavailableError, type AiProvider } from './provider.js';

let cached: AiProvider | null = null;

/** Mock adapter faqat aniq belgilangan demo/test rejimida ruxsat etiladi. */
export function mockAllowed(): boolean {
  return config.demoMode || config.env === 'test';
}

export function aiProvider(): AiProvider {
  if (cached) return cached;
  if (config.ai.provider === 'anthropic') {
    cached = new AnthropicProvider(config.ai.apiKey, config.ai.model, config.ai.timeoutMs);
  } else {
    if (!mockAllowed()) {
      throw new AiUnavailableError(
        'AI provayderi sozlanmagan. `AI_PROVIDER=anthropic` + `ANTHROPIC_API_KEY` + `AI_MODEL` kiriting, '
        + 'yoki tarmoqsiz o\u2018rinbosar bilan sinash uchun `DEMO_MODE=true` qo\u2018ying. '
        + 'Rejaning qolgan qismi AI-siz ham ishlaydi.',
      );
    }
    cached = new MockProvider();
  }
  return cached;
}

/** Xato tashlamaydigan holat ma'lumoti (health va /v1/ai/status uchun). */
export function aiStatus(): {
  provider: string; model: string | null; isRealProvider: boolean; available: boolean; note: string | null;
} {
  if (config.ai.provider === 'anthropic') {
    const ready = Boolean(config.ai.apiKey && config.ai.model);
    return {
      provider: 'anthropic', model: config.ai.model || null, isRealProvider: true, available: ready,
      note: ready ? null : 'ANTHROPIC_API_KEY yoki AI_MODEL sozlanmagan.',
    };
  }
  return {
    provider: 'mock', model: 'rule-based-stub', isRealProvider: false, available: mockAllowed(),
    note: mockAllowed()
      ? 'Demo rejimi: javoblar tarmoqsiz o\u2018rinbosardan. Bu AI sifatining dalili emas.'
      : 'AI provayderi sozlanmagan. Reja, sessiya va statistika AI-siz ishlaydi.',
  };
}

/** Testlar uchun provayderni almashtirish. */
export function setAiProvider(p: AiProvider | null) {
  cached = p;
}

export * from './provider.js';
