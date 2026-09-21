import type { AiProvider, AiRequest, AiResult } from './provider.js';

/**
 * Tarmoqqa chiqmaydigan o'rinbosar. FAQAT test va `DEMO_MODE=true` uchun.
 * Bu real AI emas: qoidaga asoslangan oddiy ajratgich. Uning natijasi AI sifati dalili emas.
 */
export class MockProvider implements AiProvider {
  readonly name = 'mock';
  readonly model = 'rule-based-stub';
  readonly isReal = false;

  async complete(req: AiRequest): Promise<AiResult> {
    const usage = { inputTokens: 0, outputTokens: 0 };
    const last = req.messages.at(-1)?.content ?? '';
    if (req.jsonSchema?.name === 'plan_extraction') {
      return { json: extractPlanHeuristic(sourceTextOf(last)), usage, provider: this.name, model: this.model };
    }
    if (req.jsonSchema?.name === 'plan_patch_proposal') {
      return { json: emptyProposal(), usage, provider: this.name, model: this.model };
    }
    if (req.jsonSchema?.name === 'weekly_review') {
      return {
        json: {
          narrative: 'Bu yozuvni qoidaga asoslangan o‘rinbosar tayyorladi. Raqamlar ilova hisobidan olingan.',
          observation: 'Qayd qamrovi pastligi xulosani cheklaydi.',
          suggestFollowUp: false,
        }, usage, provider: this.name, model: this.model,
      };
    }
    return {
      text: 'Demo rejimidagi o‘rinbosar javob. Real AI provayderi sozlanmagan (AI_PROVIDER=mock).',
      usage, provider: this.name, model: this.model,
    };
  }
}

function sourceTextOf(prompt: string): string {
  const m = prompt.match(/<matn>\n([\s\S]*?)\n<\/matn>/);
  return m?.[1] ?? prompt;
}

const TIME_RE = /\b([01]?\d|2[0-3]):([0-5]\d)\b/;
const DURATION_RE = /\b(\d{1,3})\s*(daqiqa|daq|min|soat)\b/i;
const SETS_RE = /\b(\d{1,2})\s*[x×хХ]\s*(\d{1,3})\b/;
const URL_RE = /https?:\/\/\S+/;
const DAYS: Record<string, number> = {
  dushanba: 1, seshanba: 2, chorshanba: 3, payshanba: 4, juma: 5, shanba: 6, yakshanba: 7,
};
const DOMAIN_WORDS: Array<[RegExp, string]> = [
  [/mashq|kuch|yugur|yurish|sport|push|squat|plank|gantel/i, 'exercise'],
  [/ovqat|nonushta|tushlik|kechki ovqat|protein|retsept|porsiya/i, 'nutrition'],
  [/uyqu|uxla|yot|uyg[‘']on/i, 'sleep'],
  [/telefon|instagram|ekran|skroll/i, 'screen'],
  [/namoz|bomdod|peshin|asr|shom|xufton|zikr|qur[‘']on/i, 'spiritual'],
];

function domainOf(text: string): string {
  for (const [re, d] of DOMAIN_WORDS) if (re.test(text)) return d;
  return 'other';
}

function slug(text: string, i: number): string {
  const base = text.toLowerCase().replace(/[^a-z0-9Ā-￿]+/g, '-').replace(/^-|-$/g, '').slice(0, 40);
  return `${base || 'amal'}-${i}`;
}

/** Oddiy qatorlar tahlili. Har bir obyekt asl matndagi joyi bilan qaytadi. */
export function extractPlanHeuristic(text: string) {
  const actions: Record<string, unknown>[] = [];
  const knowledge: Record<string, unknown>[] = [];
  const sources: Record<string, unknown>[] = [];
  const constraints: Record<string, unknown>[] = [];
  let goal: Record<string, unknown> | null = null;

  let offset = 0;
  const lines = text.split('\n');
  for (const line of lines) {
    const start = offset;
    offset += line.length + 1;
    const t = line.trim();
    if (!t) continue;
    const span = { start, end: start + line.length };

    if (/^#+\s*maqsad|^maqsad\s*[:—-]/i.test(t)) {
      const title = t.replace(/^#+\s*/, '').replace(/^maqsad\s*[:—-]\s*/i, '').trim();
      if (title) goal = { title, domain: domainOf(title), sourceSpan: span, confidence: 'from_text' };
      continue;
    }
    if (URL_RE.test(t)) {
      sources.push({ title: t.replace(URL_RE, '').replace(/^[-*\d.\s]+/, '').trim() || 'Manba', url: t.match(URL_RE)![0], sourceSpan: span });
      continue;
    }
    if (/^(cheklov|sharoit|jihoz|ish vaqti)\s*[:—-]/i.test(t)) {
      const [label, ...rest] = t.split(/[:—-]/);
      constraints.push({ category: 'other', label: label!.trim(), value: rest.join(':').trim(), sourceSpan: span, confidence: 'from_text' });
      continue;
    }

    const bullet = /^[-*•]\s+|^\d+[.)]\s+/.test(t);
    const time = t.match(TIME_RE)?.[0];
    const dur = t.match(DURATION_RE);
    const sets = t.match(SETS_RE);
    const dayHit = Object.keys(DAYS).filter((d) => new RegExp(d, 'i').test(t));

    if (bullet && (time || dur || sets || dayHit.length)) {
      const title = t.replace(/^[-*•]\s+|^\d+[.)]\s+/, '').replace(TIME_RE, '').replace(/[,;]\s*$/, '').trim();
      const i = actions.length + 1;
      actions.push({
        stableKey: slug(title, i),
        title: title.slice(0, 120),
        domain: domainOf(title),
        howSteps: sets ? [{ text: title, quantity: `${sets[1]}×${sets[2]}` }] : [],
        plannedQuantity: sets
          ? { exercises: [{ name: title.slice(0, 60), sets: Number(sets[1]), reps: Number(sets[2]) }] }
          : dur ? { minutes: toMinutes(dur) } : undefined,
        durationMin: dur ? toMinutes(dur) : undefined,
        scheduleRule: dayHit.length
          ? { kind: 'weekly', days: dayHit.map((d) => DAYS[d]!), ...(time ? { time } : {}) }
          : { kind: 'daily', ...(time ? { time } : {}) },
        sourceSpan: span,
        confidence: time || sets ? 'from_text' : 'ai_guess',
      });
      continue;
    }

    if (bullet || t.length > 60) {
      knowledge.push({ title: t.slice(0, 60), body: t, sourceSpan: span, confidence: 'from_text' });
    }
  }

  return {
    goal, constraints, phases: [], actions, knowledge, sources,
    openQuestions: actions.length === 0 ? ['Matndan aniq amal ajratilmadi; qo‘lda kiritish kerak.'] : [],
  };
}

function toMinutes(m: RegExpMatchArray): number {
  const n = Number(m[1]);
  return /soat/i.test(m[2] ?? '') ? n * 60 : n;
}

function emptyProposal() {
  return {
    title: 'O‘zgarish taklif qilinmadi',
    summary: 'Qoidaga asoslangan o‘rinbosar reja o‘zgarishini taklif qilmaydi.',
    rationale: 'Real AI provayderi sozlanmagan.',
    assumptions: [], ops: [], unverifiedClaims: [],
  };
}
