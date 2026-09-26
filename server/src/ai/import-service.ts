import { createHash } from 'node:crypto';
import { z } from 'zod';
import { pool, tx, type Db } from '../db/pool.js';
import { aiProvider } from './index.js';
import { recordAiTokens, reserveAiRequest } from './quota.js';
import { AiUnavailableError } from './provider.js';
import { IMPORT_SYSTEM, wrapUntrusted } from './prompts.js';
import { planExtraction, planExtractionJsonSchema, type PlanExtraction } from './schemas.js';
import { unmappedSegments, coverageRatio, type Span } from '../domain/segments.js';
import { createVersion, regenerateOccurrences } from '../db/plan-repo.js';
import { actionDefinitionInput, actionPatchFields, isoDate, phaseInput } from '../domain/types.js';
import { err } from '../domain/errors.js';
import { todayIn } from '../domain/dates.js';
import { audit } from '../domain/proposal-service.js';
import { config } from '../lib/config.js';

export const JSON_IMPORT_VERSION = 1;

/** Versiyalangan JSON import formati. Versiyasi mos kelmasa import to'xtaydi. */
export const jsonImport = z.object({
  strideImportVersion: z.literal(JSON_IMPORT_VERSION),
  goal: z.object({
    title: z.string().min(1), domain: z.string(), description: z.string().nullish(), outcomeCriterion: z.string().nullish(),
  }).nullish(),
  constraints: z.array(z.object({ category: z.string(), label: z.string(), value: z.string() })).default([]),
  phases: z.array(z.record(z.string(), z.unknown())).default([]),
  actions: z.array(z.record(z.string(), z.unknown())).default([]),
  knowledge: z.array(z.object({ title: z.string(), body: z.string(), relatedActionKeys: z.array(z.string()).default([]) })).default([]),
  sources: z.array(z.object({ title: z.string(), url: z.string().nullish(), claim: z.string().nullish() })).default([]),
});

export interface StartImportArgs {
  userId: string;
  content: string;
  mime: 'text/plain' | 'text/markdown' | 'application/json';
  sourceLabel?: string;
}

export async function startImport(args: StartImportArgs) {
  const hash = createHash('sha256').update(args.content).digest('hex');

  const existingDoc = await pool.query(
    'select id from raw_documents where user_id = $1 and content_hash = $2', [args.userId, hash],
  );
  if (existingDoc.rows[0]) {
    const prior = await pool.query(
      `select id, status, plan_id from import_sessions where raw_document_id = $1 order by created_at desc limit 1`,
      [existingDoc.rows[0].id],
    );
    const last = prior.rows[0];
    if (last && last.status !== 'failed') {
      // Takroriy import dublikat yaratmaydi — mavjud sessiyaga qaytariladi.
      return {
        importId: last.id as string, duplicate: true as const,
        status: last.status as string, planId: last.plan_id as string | null,
      };
    }
    if (last) {
      // Oldingi urinish yiqilgan: AYNI hujjat uchun qayta ishlaymiz.
      // Holat almashuvi shartli — parallel qayta urinish ikki marta ishlamaydi.
      const claimed = await pool.query(
        `update import_sessions set status='extracting', error=null, updated_at=now()
          where id=$1 and status='failed' returning id`,
        [last.id],
      );
      if (!claimed.rows[0]) {
        return {
          importId: last.id as string, duplicate: true as const,
          status: 'extracting', planId: null,
        };
      }
      return processImport(args, existingDoc.rows[0].id as string, last.id as string);
    }
  }

  const docId = existingDoc.rows[0]?.id ?? (await pool.query(
    // Bir vaqtdagi ikki bir xil import 500 bermasin: mavjud hujjat qaytadi.
    `insert into raw_documents (user_id, content, content_hash, mime, source_label)
     values ($1,$2,$3,$4,$5)
     on conflict (user_id, content_hash) do update set content_hash = excluded.content_hash returning id`,
    [args.userId, args.content, hash, args.mime, args.sourceLabel ?? null],
  )).rows[0].id as string;

  const session = await pool.query(
    `insert into import_sessions (user_id, raw_document_id, status) values ($1,$2,'extracting') returning id`,
    [args.userId, docId],
  );
  return processImport(args, docId, session.rows[0].id as string);
}

/** Ajratish bosqichi. Qayta urinishda ham xuddi shu yo'l ishlatiladi. */
async function processImport(args: StartImportArgs, docId: string, importId: string) {
  try {
    const { extraction, provider, model } = args.mime === 'application/json'
      ? { ...fromJson(args.content), provider: 'deterministic', model: 'json-v1' }
      : await extractWithAi(args.content, args.userId);

    const spans: Span[] = collectSpans(extraction);
    const segments = unmappedSegments(args.content, spans);
    // Bayt-bayt bir xil bo'lmasa ham, mavjud reja bilan ustma-ust tushish aniqlanadi.
    const overlaps = await findOverlappingPlans(args.userId, extraction.actions.map((a) => a.stableKey));
    await pool.query(
      `update import_sessions set status='review', extraction=$2, unmapped_segments=$3,
              ai_provider=$4, ai_model=$5, updated_at=now() where id=$1`,
      [importId, JSON.stringify(extraction), JSON.stringify(segments), provider, model],
    );
    await audit(pool, args.userId, 'ai_chat', 'import.extract', 'import_session', importId,
      { provider, model, coverage: coverageRatio(args.content.length, spans) });
    return {
      importId, duplicate: false as const, status: 'review' as const,
      extraction, unmapped: segments, coverage: coverageRatio(args.content.length, spans), provider, model,
      overlappingPlans: overlaps,
    };
  } catch (e) {
    const message = e instanceof AiUnavailableError ? e.message : (e as Error).message;
    // Asl matn saqlanadi; foydalanuvchi qayta urinadi yoki qo'lda davom etadi.
    await pool.query('update import_sessions set status=$2, error=$3, updated_at=now() where id=$1',
      [importId, 'failed', message]);
    throw err.invalid(`Import ajratishda xato: ${message}`, { importId });
  }
}

/** Ajratilgan amal kalitlari allaqachon faol rejada bo'lsa, yangi reja o'rniga bog'lash taklif qilinadi. */
async function findOverlappingPlans(userId: string, keys: string[]) {
  if (!keys.length) return [];
  const r = await pool.query(
    `select pl.id as plan_id, pl.title, array_agg(a.stable_key) as shared_keys
       from action_definitions a
       join plans pl on pl.current_version_id = a.plan_version_id
      where a.user_id = $1 and a.stable_key = any($2::text[])
      group by pl.id, pl.title`,
    [userId, keys],
  );
  return r.rows.map((x) => ({ planId: x.plan_id, title: x.title, sharedKeys: x.shared_keys as string[] }));
}

async function extractWithAi(content: string, userId: string) {
  const p = aiProvider();
  if (content.length > config.ai.maxImportChars) {
    throw err.invalid(`Matn AI bilan ajratish uchun juda uzun (${content.length} belgi, chegara ${config.ai.maxImportChars}). Qismlarga bo‘lib yoki JSON formatida kiriting.`);
  }
  // Import ham kunlik AI chegarasiga kiradi va kvota chaqiruvdan oldin band qilinadi.
  const reservation = await reserveAiRequest(userId, 'import');
  let res;
  try {
    res = await p.complete({
      system: IMPORT_SYSTEM,
      messages: [{ role: 'user', content: wrapUntrusted(content) }],
      jsonSchema: planExtractionJsonSchema as never,
      maxTokens: 8192,
    });
  } catch (e) {
    await reservation.release();
    throw e;
  }
  await recordAiTokens(pool, userId, 'import', res.usage);
  const parsed = planExtraction.safeParse(res.json);
  if (!parsed.success) {
    throw new AiUnavailableError(`Javob sxemaga mos kelmadi: ${parsed.error.issues.slice(0, 3).map((i) => `${i.path.join('.')}: ${i.message}`).join('; ')}`);
  }
  return { extraction: dedupeKeys(parsed.data), provider: res.provider, model: res.model };
}

function fromJson(content: string): { extraction: PlanExtraction } {
  let raw: unknown;
  try { raw = JSON.parse(content); } catch { throw err.invalid('JSON o‘qilmadi'); }
  const obj = raw as Record<string, unknown>;
  if (obj?.strideImportVersion !== JSON_IMPORT_VERSION) {
    throw err.invalid(`JSON import versiyasi qo‘llanmaydi (kutilgan ${JSON_IMPORT_VERSION}, kelgan ${String(obj?.strideImportVersion)})`);
  }
  const p = jsonImport.parse(raw);
  const span = { start: 0, end: content.length };
  const extraction = planExtraction.parse({
    goal: p.goal ? { ...p.goal, sourceSpan: span, confidence: 'from_text' } : null,
    constraints: p.constraints.map((c) => ({ ...c, sourceSpan: span, confidence: 'from_text' })),
    phases: p.phases.map((x) => ({ ...x, sourceSpan: span, confidence: 'from_text' })),
    actions: p.actions.map((x) => ({ ...x, sourceSpan: span, confidence: 'from_text' })),
    knowledge: p.knowledge.map((x) => ({ ...x, sourceSpan: span, confidence: 'from_text' })),
    sources: p.sources.map((x) => ({ ...x, sourceSpan: span })),
    reviewPoints: [], openQuestions: [],
  });
  return { extraction: dedupeKeys(extraction) };
}

/** AI bir xil kalitni ikki marta bersa, ikkinchisi qayta nomlanadi (import ichidagi dublikat). */
function dedupeKeys(e: PlanExtraction): PlanExtraction {
  const seen = new Set<string>();
  for (const a of e.actions) {
    let k = a.stableKey;
    let i = 2;
    while (seen.has(k)) k = `${a.stableKey}-${i++}`;
    a.stableKey = k;
    seen.add(k);
  }
  const pseen = new Set<string>();
  for (const p of e.phases) {
    let k = p.stableKey;
    let i = 2;
    while (pseen.has(k)) k = `${p.stableKey}-${i++}`;
    p.stableKey = k;
    pseen.add(k);
  }
  return e;
}

function collectSpans(e: PlanExtraction): Span[] {
  const s: Span[] = [];
  if (e.goal) s.push(e.goal.sourceSpan);
  for (const x of [...e.constraints, ...e.phases, ...e.actions, ...e.knowledge, ...e.sources, ...e.reviewPoints]) s.push(x.sourceSpan);
  return s;
}

export const activateDecisions = z.object({
  planTitle: z.string().min(1).max(200).optional(),
  goalTitle: z.string().min(1).max(200).optional(),
  startOn: isoDate.optional(),
  /** Faollashtiriladigan amallar; bo'sh bo'lsa hammasi. */
  includeActionKeys: z.array(z.string()).optional(),
  /**
   * Faollashtirishdan OLDIN tuzatish. AI noto'g'ri vaqt yoki miqdor ajratsa,
   * foydalanuvchi uni shu yerda to'g'rilaydi — noto'g'ri qiymat hech bir
   * faol sessiyaga tushmaydi. Maydonlar domen sxemasi bilan tekshiriladi.
   */
  editedActions: z.array(z.object({
    stableKey: z.string().min(1),
    fields: actionPatchFields,
  })).default([]),
  /** Ajratilmagan parcha uchun qaror: bilim sifatida saqlash, amalga bog'lash yoki hisobga olmaslik. */
  segmentDecisions: z.array(z.object({
    index: z.number().int().min(0),
    decision: z.enum(['keep_as_knowledge', 'link_to_action', 'ignore']),
    actionKey: z.string().optional(),
  })).default([]),
});
export type ActivateDecisions = z.infer<typeof activateDecisions>;

export async function activateImport(ctx: { userId: string; timezone: string }, importId: string, decisions: ActivateDecisions) {
  return tx(async (c) => {
    const s = await c.query('select * from import_sessions where id=$1 and user_id=$2 for update', [importId, ctx.userId]);
    const sess = s.rows[0];
    if (!sess) throw err.notFound('Import');
    if (sess.status === 'activated') throw err.conflict('Bu import allaqachon faollashtirilgan', { planId: sess.plan_id });
    if (sess.status !== 'review') throw err.conflict(`Import holati "${sess.status}" — faollashtirib bo‘lmaydi`);

    const doc = await c.query('select content, source_label, imported_at from raw_documents where id=$1', [sess.raw_document_id]);
    const extraction = planExtraction.parse(sess.extraction);
    const today = todayIn(ctx.timezone);
    const startOn = decisions.startOn ?? today;

    const originRes = await c.query(
      `insert into origins (user_id, kind, label, occurred_on, raw_document_id, excerpt_start, excerpt_end)
       values ($1,'import',$2,$3,$4,0,$5) returning id`,
      [ctx.userId, doc.rows[0]?.source_label ?? 'Import', today, sess.raw_document_id, doc.rows[0]?.content?.length ?? 0],
    );
    const originId = originRes.rows[0].id as string;

    const goalTitle = decisions.goalTitle ?? extraction.goal?.title ?? 'Import qilingan reja';
    const goal = await c.query(
      `insert into goals (user_id, title, description, domain, outcome_criterion, origin_id)
       values ($1,$2,$3,$4,$5,$6) returning id`,
      [ctx.userId, goalTitle, extraction.goal?.description ?? null, extraction.goal?.domain ?? 'other',
       extraction.goal?.outcomeCriterion ?? null, originId],
    );
    const goalId = goal.rows[0].id as string;

    const plan = await c.query(
      'insert into plans (user_id, goal_id, title) values ($1,$2,$3) returning id',
      [ctx.userId, goalId, decisions.planTitle ?? goalTitle],
    );
    const planId = plan.rows[0].id as string;

    for (const con of extraction.constraints) {
      await c.query(
        `insert into profile_facts (user_id, category, label, value, confidence, origin_id, valid_from)
         values ($1,$2,$3,$4,$5,$6,$7)`,
        [ctx.userId, con.category, con.label, con.value,
         con.confidence === 'from_text' ? 'imported' : 'ai_inferred', originId, startOn],
      );
    }

    const sourceIds = new Map<string, string>();
    for (const src of extraction.sources) {
      const r = await c.query(
        `insert into sources (user_id, title, url, summary, status) values ($1,$2,$3,$4,'unverified') returning id`,
        [ctx.userId, src.title, src.url ?? null, src.claim ?? null],
      );
      sourceIds.set(src.title, r.rows[0].id);
      if (src.claim) {
        await c.query(
          `insert into evidence_claims (user_id, source_id, claim_text, strength, note)
           values ($1,$2,$3,'unverified','Import paytida havola ochilmagan/tekshirilmagan')`,
          [ctx.userId, r.rows[0].id, src.claim],
        );
      }
    }

    const include = decisions.includeActionKeys;
    const phaseKeys = new Set(extraction.phases.map((p) => p.stableKey));
    // Noma'lum bosqich kaliti jim tashlanmaydi — import to'xtaydi va sabab ko'rsatiladi.
    const orphan = extraction.actions
      .filter((a) => a.phaseKey && !phaseKeys.has(a.phaseKey))
      .map((a) => `${a.stableKey} -> ${a.phaseKey}`);
    if (orphan.length) {
      throw err.invalid('Amal mavjud bo\u2018lmagan bosqichga bog\u2018langan', { orphan });
    }

    const edits = new Map(decisions.editedActions.map((e) => [e.stableKey, e.fields]));
    const unknownEdits = [...edits.keys()].filter((k) => !extraction.actions.some((a) => a.stableKey === k));
    if (unknownEdits.length) {
      throw err.invalid('Tuzatish noma\u2019lum amal kalitiga tegishli', { unknown: unknownEdits });
    }

    const actions = extraction.actions
      .filter((a) => !include || include.includes(a.stableKey))
      .map((a) => actionDefinitionInput.parse({
        stableKey: a.stableKey, phaseKey: a.phaseKey ?? undefined, title: a.title, domain: a.domain,
        originId,
        purpose: a.purpose ?? undefined, whyForYou: a.whyForYou ?? undefined,
        whyIsAiGuess: a.confidence !== 'from_text',
        howSteps: a.howSteps.map((h) => ({ text: h.text, quantity: h.quantity ?? undefined, note: h.note ?? undefined })),
        plannedQuantity: a.plannedQuantity ?? undefined,
        durationMin: a.durationMin ?? undefined, equipment: a.equipment ?? undefined,
        preparation: a.preparation ?? undefined, minimalVariant: a.minimalVariant ?? undefined,
        cue: a.cue ?? undefined,
        trackedMetrics: defaultMetrics(a.domain), scheduleRule: a.scheduleRule,
        // Foydalanuvchi tuzatishi oxirida qo'llanadi.
        ...(edits.get(a.stableKey) ?? {}),
      }));
    const phases = extraction.phases.map((p) => phaseInput.parse({
      stableKey: p.stableKey, title: p.title, horizon: p.horizon,
      startsOn: p.startsOn ?? undefined, endsOn: p.endsOn ?? undefined,
      objective: p.objective ?? undefined, transitionCriterion: p.transitionCriterion ?? undefined,
      status: p.horizon === 'near' ? 'confirmed' : 'draft',
    }));

    const versionId = await createVersion(c, {
      userId: ctx.userId, planId, parentVersionId: null, author: 'import',
      reason: 'Importdan yaratildi', effectiveFrom: startOn, snapshot: { phases, actions },
    });
    await c.query('update plans set current_version_id=$2 where id=$1', [planId, versionId]);

    for (const k of extraction.knowledge) {
      const card = await c.query(
        `insert into knowledge_cards (user_id, title, body, origin_id) values ($1,$2,$3,$4) returning id`,
        [ctx.userId, k.title, k.body, originId],
      );
      for (const key of k.relatedActionKeys.length ? k.relatedActionKeys : [null]) {
        await c.query(
          'insert into knowledge_links (user_id, knowledge_card_id, plan_id, action_stable_key) values ($1,$2,$3,$4)',
          [ctx.userId, card.rows[0].id, planId, key],
        );
      }
    }

    const segments = sess.unmapped_segments as Array<{ start: number; end: number; text: string }>;
    for (const d of decisions.segmentDecisions) {
      const seg = segments[d.index];
      if (!seg || d.decision === 'ignore') continue;
      const segOrigin = await c.query(
        `insert into origins (user_id, kind, label, occurred_on, raw_document_id, excerpt_start, excerpt_end)
         values ($1,'import',$2,$3,$4,$5,$6) returning id`,
        [ctx.userId, 'Import parchasi', today, sess.raw_document_id, seg.start, seg.end],
      );
      const card = await c.query(
        `insert into knowledge_cards (user_id, title, body, origin_id) values ($1,$2,$3,$4) returning id`,
        [ctx.userId, seg.text.slice(0, 60), seg.text, segOrigin.rows[0].id],
      );
      if (d.decision === 'link_to_action' && !actions.some((x) => x.stableKey === d.actionKey)) {
        throw err.invalid('Parchani bog\u2018lash uchun mavjud amal tanlanishi kerak', { index: d.index, actionKey: d.actionKey });
      }
      await c.query(
        'insert into knowledge_links (user_id, knowledge_card_id, plan_id, action_stable_key) values ($1,$2,$3,$4)',
        [ctx.userId, card.rows[0].id, planId, d.decision === 'link_to_action' ? d.actionKey ?? null : null],
      );
    }

    const regen = await regenerateOccurrences(c, {
      userId: ctx.userId, planId, versionId,
      snapshot: { planId, versionId, versionNo: 1, title: goalTitle, phases, actions },
      effectiveFrom: startOn,
    });

    await c.query(
      `update import_sessions set status='activated', plan_id=$2, decisions=$3, activated_at=now(), updated_at=now() where id=$1`,
      [importId, planId, JSON.stringify(decisions)],
    );
    await audit(c, ctx.userId, 'user', 'import.activate', 'plan', planId, { importId, actions: actions.length, regen });
    return { planId, planVersionId: versionId, goalId, actions: actions.length, regen };
  });
}

function defaultMetrics(domain: string) {
  switch (domain) {
    case 'exercise':
      return [
        { key: 'reps', label: 'Takrorlar', unit: 'marta', kind: 'number' as const },
        { key: 'weight_kg', label: 'Og‘irlik', unit: 'kg', kind: 'number' as const },
        { key: 'difficulty', label: 'Qiyinlik', unit: '1-5', kind: 'rating' as const },
      ];
    case 'sleep':
      return [
        { key: 'sleep_min', label: 'Uyqu', unit: 'daqiqa', kind: 'duration_min' as const },
        { key: 'quality', label: 'Sifat', unit: '1-5', kind: 'rating' as const },
      ];
    case 'nutrition':
      return [{ key: 'portions', label: 'Porsiya', unit: 'dona', kind: 'number' as const }];
    case 'screen':
      return [{ key: 'screen_min', label: 'Ekran vaqti', unit: 'daqiqa', kind: 'duration_min' as const }];
    case 'spiritual':
      return [{ key: 'count', label: 'Miqdor', unit: 'marta', kind: 'number' as const }];
    default:
      return [{ key: 'minutes', label: 'Davomiylik', unit: 'daqiqa', kind: 'duration_min' as const }];
  }
}

export { pool as _pool };
export type { Db };
