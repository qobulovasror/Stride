import Anthropic from '@anthropic-ai/sdk';
import { AiUnavailableError, type AiProvider, type AiRequest, type AiResult } from './provider.js';

/**
 * Yagona real provayder integratsiyasi.
 * Model nomi kodda qotirilmagan — `AI_MODEL` env o'zgaruvchisidan keladi.
 * Qat'iy JSON uchun tool-use ishlatiladi (`tool_choice` majburiy).
 */
export class AnthropicProvider implements AiProvider {
  readonly name = 'anthropic';
  readonly isReal = true;
  private client: Anthropic;

  constructor(apiKey: string, readonly model: string, timeoutMs = 60_000) {
    if (!apiKey) throw new AiUnavailableError('ANTHROPIC_API_KEY sozlanmagan');
    if (!model) throw new AiUnavailableError('AI_MODEL sozlanmagan');
    // HTTP so'rov ichida kutiladi: uzoq osilib qolmaslik va takroriy pullik urinishlarni cheklash.
    this.client = new Anthropic({ apiKey, timeout: timeoutMs, maxRetries: 1 });
  }

  async complete(req: AiRequest): Promise<AiResult> {
    try {
      const common = {
        model: this.model,
        max_tokens: req.maxTokens ?? 4096,
        system: req.system,
        messages: req.messages.map((m) => ({ role: m.role, content: m.content })),
      };
      if (req.jsonSchema) {
        const res = await this.client.messages.create({
          ...common,
          tools: [{
            name: req.jsonSchema.name,
            description: req.jsonSchema.description,
            input_schema: req.jsonSchema.schema as Anthropic.Tool.InputSchema,
          }],
          tool_choice: { type: 'tool', name: req.jsonSchema.name },
        });
        const block = res.content.find((b) => b.type === 'tool_use');
        if (!block || block.type !== 'tool_use') throw new AiUnavailableError('Provayder tuzilgan javob qaytarmadi');
        return {
          json: block.input,
          usage: { inputTokens: res.usage.input_tokens, outputTokens: res.usage.output_tokens },
          provider: this.name, model: this.model,
        };
      }
      const res = await this.client.messages.create(common);
      const text = res.content.filter((b) => b.type === 'text').map((b) => (b as { text: string }).text).join('\n');
      return {
        text,
        usage: { inputTokens: res.usage.input_tokens, outputTokens: res.usage.output_tokens },
        provider: this.name, model: this.model,
      };
    } catch (e) {
      if (e instanceof AiUnavailableError) throw e;
      throw new AiUnavailableError(`Anthropic so‘rovi bajarilmadi: ${(e as Error).message}`, e);
    }
  }
}
