export interface AiMessage { role: 'user' | 'assistant'; content: string }

export interface AiRequest {
  system: string;
  messages: AiMessage[];
  /** Berilsa, provayder javobni shu JSON sxemaga keltirishi kerak. */
  jsonSchema?: { name: string; description: string; schema: Record<string, unknown> };
  maxTokens?: number;
}

export interface AiResult {
  text?: string;
  json?: unknown;
  usage: { inputTokens: number; outputTokens: number };
  provider: string;
  model: string;
}

/** Provayder almashtiriladigan. Yangi provayder shu interfeysni bajaradi. */
export interface AiProvider {
  readonly name: string;
  readonly model: string;
  readonly isReal: boolean;
  complete(req: AiRequest): Promise<AiResult>;
}

export class AiUnavailableError extends Error {
  constructor(message: string, readonly cause_?: unknown) {
    super(message);
    this.name = 'AiUnavailableError';
  }
}
