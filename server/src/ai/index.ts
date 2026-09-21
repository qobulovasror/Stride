import { config } from '../lib/config.js';
import { AnthropicProvider } from './anthropic.js';
import { MockProvider } from './mock.js';
import type { AiProvider } from './provider.js';

let cached: AiProvider | null = null;

export function aiProvider(): AiProvider {
  if (cached) return cached;
  if (config.ai.provider === 'anthropic') cached = new AnthropicProvider(config.ai.apiKey, config.ai.model);
  else cached = new MockProvider();
  return cached;
}

/** Testlar uchun provayderni almashtirish. */
export function setAiProvider(p: AiProvider | null) {
  cached = p;
}

export * from './provider.js';
