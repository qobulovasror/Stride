# Stride — arxitektura

Sana: 2026-09-21 · Manba: `mahsulot-rejasi.md` v0.2, `mobile-ux-rejasi.md` v0.2, `design-research.md` v0.2

## 1. Umumiy ko'rinish

```mermaid
flowchart LR
    M["Android ilova<br/>Flutter + SQLite"] -- REST --> API
    X["Tashqi AI mijozi"] -- "MCP / Streamable HTTP" --> MCP
    subgraph SRV["TypeScript backend (modulli monolit)"]
      API["REST: /v1/*"]
      MCP["MCP: /mcp + OAuth 2.1"]
      AI["Ichki AI: chat, import, sharh"]
      DOM["domain/<br/>validatorlar + taklif qo'llash + statistika"]
      API --> DOM
      MCP --> DOM
      AI --> DOM
    end
    DOM --> PG[(PostgreSQL)]
    AI -. "AiProvider interfeysi" .-> PRV["Anthropic | mock"]
```

## 2. Qatlamlar va takrorlanmaslik qoidasi

| Qatlam | Joy | Mas'uliyat |
|---|---|---|
| UI | `mobile/lib/ui` | Faqat ko'rinish va foydalanuvchi oqimi |
| Mobil ma'lumot | `mobile/lib/data` | SQLite kesh, offline navbat, HTTP mijoz |
| Mobil domen | `mobile/lib/domain` | Sessiya qoralamasi, model parsing (server qoidasini takrorlamaydi) |
| Server API | `server/src/api` | HTTP, autentifikatsiya, kirish validatsiyasi |
| MCP | `server/src/mcp` | Protokol vositalari, ruxsat tekshiruvi |
| Ichki AI | `server/src/ai` | Prompt, sxema, import quvuri |
| **Domen** | `server/src/domain` | **Yagona haqiqat: reja qoidalari, taklif qo'llash, statistika** |
| Saqlash | `server/src/db` | Repozitoriylar, SQL migratsiyalar |

**Asosiy qoida:** reja hech qachon to'g'ridan-to'g'ri o'zgartirilmaydi. Uchala kirish yo'li
(`mobil REST`, `MCP`, `ichki AI`) bir xil funksiyalarga boradi:

- `domain/proposal-service.ts::createProposal` — taklifni tekshiradi (quruq qo'llash) va saqlaydi
- `domain/proposal-service.ts::decideProposal` — atomar qabul/rad qilish
- `domain/plan-ops.ts::applyOps` — operatsiya semantikasi va qoidalar
- `domain/stats.ts` — barcha statistika

Qo'lda tahrir ham istisno emas: `POST /v1/plans/:id/edit` ichida `createProposal` + `decideProposal(accept)` chaqiriladi.

## 3. Ma'lumot egaligi

| Ma'lumot | Haqiqat manbai | Telefonda |
|---|---|---|
| Reja versiyalari, bosqichlar, amallar | Server (Postgres) | O'qish uchun snapshot |
| Sessiyalar (`scheduled_occurrences`) | Server | Kunlik kesh |
| Bajarish qaydlari | Server | Avval lokal, keyin navbat orqali |
| Yarim qolgan sessiya holati | **Faqat telefon** (`session_drafts`) | Ilova qayta ochilganda tiklanadi |
| Import asl matni, manbalar, takliflar | Server | Kesh yo'q (tarmoq kerak) |

Sessiya qoralamasi ataylab serverga yuborilmaydi: u tugallanmagan, qurilmaga xos holat.
Serverga faqat yakuniy yoki qisman **natija** yoziladi.

## 4. Domen modeli

```
User ─┬─ ProfileFact (AI konteksti, valid_from/valid_to, share_with_ai)
      ├─ Consent (AI ulashish doiralari)
      ├─ Goal ── Plan ── PlanVersion ─┬─ Phase
      │                               └─ ActionDefinition (stable_key bilan)
      ├─ ScheduledOccurrence (occurrence_key = plan:action:original_date)
      │     └─ CompletionEvent (client_event_id bilan idempotent)
      ├─ Measurement, SleepSegment
      ├─ RawDocument ── Origin ── KnowledgeCard / ActionDefinition
      ├─ Source ── EvidenceClaim (strength: source_backed | planning_decision | unverified)
      ├─ ImportSession (extraction + unmapped_segments)
      ├─ ChangeProposal (base_version_id, ops, scope, effective_from)
      ├─ PrayerSchedule ── PrayerTime (har sana alohida qator)
      └─ AccessGrant (mobile | mcp), OAuthClient, OAuthCode
```

### Rejadagi va bajarilgan miqdor alohida

- Reja: `action_definitions.planned_quantity` (masalan `{exercises:[{sets:3, reps:8, weightKg:8}]}`)
- Haqiqiy: `completion_events.actual_payload` (masalan `{sets:[{reps:8},{reps:7}]}`)

Ular hech qachon bir maydonga yozilmaydi va UI da ham `Rejada` / `Haqiqiy` deb ajratiladi.

### `stable_key` nega kerak

Reja versiyasi almashganda `action_definitions` qatorlari yangidan yaratiladi. `stable_key`
sessiyalarni, bilim havolalarini va statistikani versiyalar orasida bog'lab turadi.
Sessiya `plan_version_id` ni saqlaydi — shu sababli o'tmishdagi qayd o'sha paytdagi reja bilan bog'liq qoladi.

### Sessiyani ikki marta sanamaslik

`occurrence_key = "<planId>:<actionStableKey>:<original_date>"` — `user_id` bilan unikal.
Ko'chirish yangi qator yaratmaydi: `scheduled_date` o'zgaradi, `moved_count` oshadi, `original_date` saqlanadi.
Statistika qoidasi (`domain/stats.ts::bucketOf`):

1. `scheduled_date` davr ichida bo'lsa → holati bo'yicha bucket (o'tmishdagi qaydsiz sessiya `no_record`).
2. Aks holda `original_date` davr ichida bo'lsa → `moved`.
3. Ikkala shart bir vaqtda bajarilmaydi ⇒ bitta sessiya bitta bucketga tushadi.

### Uyqu sanasi

`domain/sleep.ts::attributeSleepDate`: bo'lak **12:00 dan oldin** tugasa — uyg'ongan kun sanasiga,
aks holda boshlangan kun sanasiga. Yarim tundan o'tgan uyqu va bomdoddan keyingi ikkinchi bo'lak
bir sanaga yig'iladi; kunduzgi uyqu o'z kuniga tushadi.

## 5. Versiyalash va takliflar

```mermaid
sequenceDiagram
    participant C as Mijoz (mobil / MCP / ichki AI)
    participant S as proposal-service
    participant DB as Postgres
    C->>S: createProposal(baseVersionId, ops)
    S->>S: applyOps (quruq) — qoidalar, qulf, to'qnashuvlar
    S->>DB: change_proposals (pending | stale)
    C->>S: decideProposal(accept)
    S->>DB: BEGIN; lock proposal; lock plan
    S->>S: base_version_id == plans.current_version_id?
    alt mos emas
      S->>DB: status = stale; ROLLBACK ⇒ 409
    else mos
      S->>DB: yangi plan_version + phases + actions
      S->>DB: UPDATE plans SET current_version_id WHERE current_version_id = base
      S->>DB: sessiyalarni effective_from dan qayta generatsiya
      S->>DB: COMMIT
    end
```

- **Rad etish** rejani umuman o'zgartirmaydi; `decline_persistence='never_again'` bo'lsa
  `proposal_preferences` ga yoziladi va keyingi AI kontekstiga qo'shiladi.
- **Eskirgan taklif** ikki joyda ushlanadi: yozishdan oldin (`for update` + optimistik `WHERE`)
  va o'qishda (`GET /v1/proposals` joriy versiya bilan solishtiradi).
- **Bir vaqtda ikki tasdiq:** ikkinchisi `409 stale_plan_version` oladi.
  Boshqa kutayotgan takliflarni "eskirgan" deb belgilash tranzaksiyadan **tashqarida** bajariladi —
  aks holda ikki tasdiq o'zaro deadlock beradi (bu xato test bilan ushlangan).
- **Rollback** eski mazmun bilan **yangi** versiya yaratadi. `completion_events` hech qachon o'chirilmaydi.
- **Kuchga kirish sanasi** o'tmishga tushmaydi (`normalizeEffectiveFrom`): eski qaydlar o'zgarmaydi.

### Sessiyalarni qayta generatsiya

`regenerateOccurrences` faqat `effective_from` dan boshlab ishlaydi va:

- `status='planned'` bo'lgan qatorlarni yangilaydi,
- qayd yozilgan sessiyalarni **tegmaydi**,
- foydalanuvchi ko'chirgan sessiyaning sanasini saqlaydi (`moved_count > 0`),
- rejadan chiqarilgan amalning kelajakdagi, qaydsiz sessiyalarini olib tashlaydi.

## 6. Offline va sinxronlash

| Bosqich | Xulq |
|---|---|
| O'qish | Avval SQLite keshi, keyin server. Tarmoq yo'q bo'lsa kesh ko'rsatiladi + banner |
| Yozish | Lokal holat darhol yangilanadi, yozuv `outbox` ga tushadi |
| Yuborish | `POST /v1/records/sync` — `clientEventId` unikal, qayta yuborish dublikat yaratmaydi |
| To'qnashuv | Bitta sessiyaga ikki xil qayd kelsa `has_conflict=true`, ikkalasi saqlanadi, UI tanlashni so'raydi |
| MCP ko'rinishi | Har javobda `serverDataAsOf` va `lastDeviceSyncAt`; MCP telefondagi bazani ko'rmaydi |

Idempotentlik server tomonida: `unique (user_id, client_event_id)` + `on conflict do nothing`.

## 7. AI integratsiyasi

### Adapter

`AiProvider` interfeysi: `complete({system, messages, jsonSchema, maxTokens})`.
Amalga oshirilganlar: `AnthropicProvider` (tool-use orqali qat'iy JSON) va `MockProvider` (tarmoqsiz).
Model `AI_MODEL` env dan; kodda qotirilmagan.

**Nega Anthropic:** tool-use orqali sxemaga majburlash, uzun o'zbekcha import matni uchun katta kontekst.
Bu yakuniy majburiyat emas — interfeys ortida OpenAI yoki boshqasi qo'shiladi.

**Mock chegarasi.** `MockProvider` faqat `DEMO_MODE=true` yoki `NODE_ENV=test` bilan tanlanadi.
Aks holda `aiProvider()` `AiUnavailableError` tashlaydi va AI yo'llari `503` qaytaradi —
reja, sessiya va statistika esa odatdagidek ishlaydi. Namuna ma'lumot (`npm run seed:demo`)
ham shu bayroqqa bog'langan.

### Qat'iy chegaralar

1. **Statistikani AI hisoblamaydi.** `domain/stats.ts` hisoblaydi, natija promptga `<statistika>` sifatida kiradi.
   Haftalik sharhda AI faqat matn yozadi; raqamlar javobdan emas, bazadan o'qiladi.
2. **AI javobi ikki bosqichda tekshiriladi:** avval zod sxemasi, keyin `planOps` + `applyOps` domen qoidalari.
   O'tmagan taklif rejaga umuman tegmaydi va foydalanuvchiga "tekshiruvdan o'tmadi" deb ko'rsatiladi.
3. **Import matni ma'lumot, ko'rsatma emas.** `<matn>` tegi bilan o'raladi; import quvuri
   ruxsat/hisob jadvallariga umuman yozmaydi (struktura darajasidagi kafolat, test bilan tasdiqlangan).
4. **Tekshirilmagan da'volar** `unverified_claims` da saqlanadi va ko'rib chiqish oynasida ajratib ko'rsatiladi.
5. **Qulflangan amal** (`locked_by_user`) va ma'naviy amal yuklamasi — AI uchun yopiq.
6. **Kunlik so'rov chegarasi** (`AI_DAILY_REQUEST_LIMIT`) va `ai_usage` hisobi.
7. **Ulashish doiralari amalda qo'llanadi.** `buildAiContext` `consents` jadvalini o'qiydi:
   `profile` o'chiq bo'lsa profil faktlari umuman yuborilmaydi; `health_records` o'chiq bo'lsa
   `health` toifasidagi faktlar chiqariladi; `spiritual` o'chiq bo'lsa ma'naviy amallar reja
   snapshot'idan va statistikadan olib tashlanadi. Standart holat: faqat `profile` yoqiq.
   AI promptda `<yashirilgan>` bloki orqali biror qism berilmaganini biladi, lekin mazmunini ko'rmaydi.

### Import quvuri

```
matn → raw_documents (content_hash bilan dedupe)
     → AI/deterministik ajratish → extraction (sourceSpan bilan)
     → unmappedSegments() DETERMINISTIK hisoblanadi (AI aytganiga tayanmaydi)
     → foydalanuvchi tekshiruvi (bilim / amalga bog'lash / hisobga olmaslik)
     → activateImport: goal + plan + version + occurrences
```

Takroriy import ikki darajada ushlanadi: bayt-bayt bir xil matn (`content_hash`) va
mavjud reja bilan kalit ustma-ustligi (`overlappingPlans`).

## 8. MCP autentifikatsiyasi

- **Protokol:** `@modelcontextprotocol/sdk`, Streamable HTTP, `POST /mcp`, stateless (har so'rovga yangi server).
- **Auth:** OAuth 2.1 authorization code + PKCE (S256), dinamik mijoz ro'yxati, 90 kunlik token.
- **Foydalanuvchi faqat tokendan aniqlanadi.** Vositalar `userId` argumentini qabul qilmaydi;
  `planId` berilsa ham `where user_id = $token_user` bilan cheklanadi.
- **Doira (scope):** `plan:read`, `progress:read`, `sources:read`, `proposal:write`, `record:write`.
  Har vosita `requireScope` chaqiradi.
- **Bekor qilish:** `access_grants.revoked_at` — keyingi so'rov darhol 401 oladi.
- Tokenlar bazaga HMAC-SHA256 (`TOKEN_PEPPER`) bilan yoziladi, ochiq matnda emas.

## 9. Dizayn tizimi

- Rang tokenlari `mobile/lib/theme/tokens.dart` da. Yashil qiymatlar `design-research.md` dan
  aynan olingan; indigo va terrakota hujjatda hex bilan berilmagani uchun shu yerda tanlandi.
- Barcha juftliklar `mobile/test/contrast_test.dart` da WCAG formulasi bilan tekshiriladi:
  matn ≥ 4.5:1, matnsiz element ≥ 3:1. Sinov paytida `outline` ranglari kontrast yetmagani
  uchun to'qlashtirildi.
- Neytral yuzalar; rangli urg'u faqat asosiy harakat, tanlangan bo'lim va mazmunli holatlarda.
- Holat rangdan tashqari **matn + belgi** bilan ham ifodalanadi (`StatusChip`).
- Bosish maydoni ≥ 48 dp, asosiy tugma 56 dp; `Space` tokenlari 4/8 dp panjarada.

## 10. Asosiy texnik qarorlar

| Qaror | Sabab |
|---|---|
| ORM o'rniga SQL migratsiyalar + `pg` | Sxema ko'rinadi, reviewga qulay; keraksiz abstraksiya yo'q |
| Argon2 o'rniga `node:crypto` scrypt | Native build talab qilmaydi, standart kutubxona |
| Bitta sessiya = bitta qator | Ko'chirishni ikki marta sanamaslikning eng sodda kafolati |
| `stale` belgilash tranzaksiyadan tashqarida | Bir vaqtdagi ikki tasdiqda deadlock oldini oladi |
| Sessiya qoralamasi faqat telefonda | Tugallanmagan, qurilmaga xos holat; serverni ifloslantirmaydi |
| MCP stateless transport | Har so'rov o'z autentifikatsiyasi bilan; sessiya holati saqlanmaydi |
| Sana hisobi faqat `YYYY-MM-DD` matnida | `Date` obyekti mahalliy mintaqada kun chegarasini siljitadi |
| Riverpod 2.6 (3.x emas) | Dart 3.11.5 bilan mos keladigan eng yangi versiya |
