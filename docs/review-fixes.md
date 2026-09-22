# Review topilmalarini tuzatish

Manba: `stride-code-review.md` (HEAD `403d44e`). Tartib reviewda ko'rsatilganidek:
**R1/R2 → R3/R4/R5/R6 → R8/R7 → R9/R10/R11/R12.**

Har topilma uchun: tasdiqlash, ildiz sabab, o'zgargan fayllar, test natijasi, qolgan cheklov.

---

## R1 · P1 — MCP tokeni mobil API orqali to'liq yozish huquqini oladi · **tuzatildi**

**Tasdiqlash.** `test/integration/security.test.ts` yozildi: MCP granti bilan
`PUT /v1/consents`, `POST /v1/proposals/:id/decide`, `POST /v1/plans/:id/edit`,
`GET /v1/me/export`, `DELETE /v1/me`, `GET /v1/today`, `POST /v1/records/sync`.
Tuzatishdan **oldin 6 testdan 5 tasi yiqildi** (403 o'rniga 200 qaytdi).

**Ildiz sabab.** `authHook` faqat token haqiqiyligini tekshirardi. `requirePrincipal`
`kind` ni umuman ko'rmasdi, `/v1/*` esa MCP scope tekshiruvisiz ishlardi.

**Qaror.** `/v1/*` — hisob egasining ilovasi uchun yagona yuza; MCP uchun yagona yuza `/mcp`.
Har ikkisi ham bir xil domen xizmatiga boradi, lekin ruxsat chegarasi ajratilgan.
Bu "MCPdan foydalanishga ataylab ochilgan yo'l" hozircha yo'qligini ham aniq qiladi.

**O'zgargan fayllar**
- `server/src/lib/auth.ts` — `requirePrincipal(req, kind?)`; mos kelmasa 403 va tushunarli xabar.
- `server/src/api/util.ts` — `authHook` `'mobile'` talab qiladi.
- `server/test/integration/security.test.ts` — yangi (6 test).

**Test natijasi.** 6/6 o'tdi; mobil tokenning odatiy oqimi buzilmadi.

**Qolgan cheklov.** Testlar grantni to'g'ridan-to'g'ri `access_grants` ga yozadi.
Haqiqiy OAuth oqimi orqali olingan token bilan REST yo'llari alohida tekshirilmadi —
`mcp.test.ts` OAuth oqimini to'liq yuritadi, lekin faqat `/mcp` yuzasida.

---

## R2 · P1 — AI ruxsatlari barcha yuborish yo'llarida bajarilmaydi · **tuzatildi**

**Tasdiqlash.** `test/integration/ai-consent.test.ts` — provayderga ketgan **haqiqiy payload**
yozib olinadi (system + barcha xabarlar), faqat `facts` massivi emas.
Tuzatishdan **oldin 6 testdan 5 tasi yiqildi**: `health_records=false` bo'lsa ham mashq/uyqu
statistikasi chatga kirardi; `weeklyReview` `buildAiContext` ni butunlay chetlab o'tardi;
ruxsat bekor qilingach eski chat tarixi orqali ma'lumot qaytardi.

**Ildiz sabab.** Ruxsat filtri faqat profil faktlariga qo'llangan edi va faqat bitta
chaqiruv yo'lida turardi. Statistika, reja snapshot'i va chat tarixi filtrsiz o'tardi.

**Qaror.** Soha → ruxsat xaritasi bitta modulda; barcha AI chaqiruvlari bitta
kontekst quruvchidan o'tadi; foydalanuvchiga ko'rsatiladigan to'liq statistika
AIga yuboriladigan subsetdan ajratildi.

| Soha | Ruxsat |
|---|---|
| `exercise`, `sleep`, `nutrition` | `health_records` |
| `spiritual` | `spiritual` |
| `screen`, `other` | doim ochiq (sog'liq/diniy ma'lumot emas) |

**Standart qiymatlar va sababi** (`server/src/ai/consent.ts::DEFAULT_CONSENTS`):
`profile=true`, `health_records=true`, `spiritual=false`, `chat_excerpts=false`.
Ilovaning asosiy AI vazifalari (tushuntirish, vaqtga moslash, haftalik sharh) reja va
bajarish qaydlarisiz umuman ishlamaydi; ular bir teginishda o'chiriladi va nima
yuborilayotgani AI ekranida ko'rinadi. Diniy amal ma'lumoti va import qilingan suhbat
parchalari esa ataylab yoqilmaguncha yuborilmaydi.

**Chat tarixidan qaytish.** `chat_messages.context_scopes` ustuni (migratsiya `002`)
har xabar qaysi doiralar bilan tuzilganini saqlaydi. Kontekstga faqat
`context_scopes <@ hozirgi_ruxsatlar` bo'lgan xabarlar kiradi — ruxsat bekor qilinsa,
eski xabar qayta yuborilmaydi.

**O'zgargan fayllar**
- `server/src/ai/consent.ts` — yangi: doiralar, standart qiymatlar, soha xaritasi.
- `server/src/ai/context.ts` — qayta yozildi: filtrlangan snapshot + statistika + `withheld`.
- `server/src/ai/chat-service.ts` — chat va `weeklyReview` bitta kontekstdan; tarix filtri.
- `server/src/api/ai-routes.ts` — `/v1/ai/context` `withheldFromAi` va `grantedScopes` qaytaradi.
- `server/src/api/auth-routes.ts`, `server/src/db/seed-demo.ts` — standart qiymatlar bir joydan.
- `server/migrations/002_ai_consent_scopes.sql` — yangi ustun.
- `server/test/integration/ai-consent.test.ts` — yangi (6 test).

**Test natijasi.** 6/6 o'tdi. Mavjud `ai.test.ts` dagi standart qiymat kutilmalari
yangi hujjatlashtirilgan qiymatlarga moslandi.

**Qolgan cheklov.** Provayder stub; real tashqi uzatish bajarilmadi.
`chat_excerpts` doirasi hozircha hech qayerda kontekstga qo'shilmaydi (import parchalari
AIga qaytarilmaydi), shuning uchun uning "yoqilgan" holati hozir hech narsani ochmaydi.

---

## R3 · P1 — «Faqat bugun» taklifi ertangi amallarni ham o'zgartiradi · **tuzatildi**

**Tasdiqlash.** `test/integration/proposal-scope.test.ts`. Tuzatishdan **oldin 4 testdan 2 tasi
yiqildi**: `scope='today'` bilan qabul qilingan `durationMin=5` ertangi sessiyada ham 5 bo'lib qoldi;
`today` doirasida yangi amal qo'shish ham o'tib ketdi.

**Ildiz sabab.** `scope` faqat saqlanardi. `decideProposal` har holatda `applyOps` +
`createVersion` + butun ufqni `regenerateOccurrences` qilardi.

**Qaror — uchta doiraning haqiqiy semantikasi:**

| Doira | Nima bo'ladi | Reja versiyasi |
|---|---|---|
| `today` | Faqat `effective_from` sanasidagi sessiyalarga **chetlanish** qo'yiladi | Yaratilmaydi |
| `future_occurrences` | Amal ta'rifi o'zgaradi, `effective_from` dan sessiyalar qayta hosil bo'ladi | Yangi versiya |
| `phase_rule` | Xuddi shunday, lekin kuchga kirish sanasi tegishli **bosqich boshidan** (o'tmishga tushmaydi) | Yangi versiya |

`today` doirasida faqat sessiya darajasidagi maydonlar ruxsat etiladi
(`durationMin`, `plannedQuantity`, `minimalVariant`) va `remove_action` shu kungi sessiyani
bekor qiladi. Reja tuzilmasini o'zgartiradigan operatsiya tushunarli xato bilan rad etiladi —
UI yorlig'i emas, domen qoidasi.

**O'zgargan fayllar**
- `server/src/domain/occurrence-override.ts` — yangi: chetlanish sxemasi, `opsToOverrides`.
- `server/src/domain/proposal-service.ts` — `today` uchun alohida shox; `phase_rule` uchun
  bosqich boshidan kuchga kirish.
- `server/migrations/003_occurrence_overrides.sql` — `overrides`, `cancelled_at`, `archived_at`,
  `change_proposals.applied_as`.
- `server/src/api/record-routes.ts`, `server/src/db/stats-repo.ts` — chetlanish o'qishda qo'llanadi.
- `server/test/integration/proposal-scope.test.ts` — yangi (4 test).

**Test natijasi.** 4/4 o'tdi. Qayd yozilgan sessiya chetlanishdan keyin ham `done` bo'lib qoladi
va `completion_events` soni o'zgarmaydi.

**Qolgan cheklov.** Mobil UI hali doira tanlash muharririni bermaydi (qo'lda tahrir doim
`future_occurrences`) — bu R12 bilan birga `docs/backlog.md` §B3 da.

---

## R4 · P1 — Import amalning bosqichga bog'lanishini yo'qotadi · **tuzatildi**

**Tasdiqlash.** `test/unit/import-phase.test.ts` — `phaseKey='month2'` parse'dan keyin
`undefined` bo'lardi; provayder JSON sxemasida maydon umuman yo'q edi. 3 testdan 2 tasi yiqildi.

**Ildiz sabab.** `extractedAction` zod sxemasida `phaseKey` yo'q edi, shuning uchun
`planExtraction.parse` uni tashlab yuborardi; `activateImport` esa ochiqcha
`phaseKey: undefined` yozardi.

**O'zgargan fayllar**
- `server/src/ai/schemas.ts` — `phaseKey` zodda va provayder JSON sxemasida.
- `server/src/ai/import-service.ts` — `phaseKey` aktivatsiyaga o'tadi; **noma'lum bosqich
  kaliti jim tashlanmaydi**, import 400 bilan to'xtaydi va qaysi amal ekanini aytadi.
- `server/test/unit/import-phase.test.ts`, `server/test/integration/import.test.ts` — yangi testlar.

**Test natijasi.** 3/3 unit + 2/2 integratsiya o'tdi. Ikki bosqichli JSON importidan keyin
ikkinchi oy amali boshlang'ich davrga chiqmaydi.

---

## R5 · P1 — Qoralama bosqich ham bajariladigan sessiyalar yaratadi · **tuzatildi**

**Tasdiqlash.** `test/unit/schedule.test.ts` ga uchta test qo'shildi; `draft` bosqichdan
bitta occurrence chiqardi, kutilgani bo'sh ro'yxat.

**Ildiz sabab.** `phaseCovers` faqat sanalarni tekshirardi, `phase.status` ni ko'rmasdi.

**Qaror va siyosat.** `status !== 'confirmed'` bo'lgan bosqich bajariladigan sessiya yaratmaydi.
**Bosqichsiz amal** (phaseKey yo'q) esa doim generatsiya qilinadi — bu ataylab tanlangan
siyosat va `schedule.ts` izohida yozilgan; test bilan qotirilgan.

**O'zgargan fayllar**
- `server/src/domain/schedule.ts` — `phaseCovers` + izoh.
- `server/test/unit/schedule.test.ts` — 3 yangi test.

**Test natijasi.** draft → 0 sessiya; `confirmed` ga o'tkazilganda → tegishli sessiyalar.

---

## R6 · P1 — Tahrirsiz davom ettirilgan reja dastlabki ufqdan keyin bo'sh qoladi · **tuzatildi**

**Tasdiqlash.** `test/integration/horizon.test.ts`. Reviewdagi ssenariy: vaqtni 35 kun
oldinga surish. Oldin sessiyalar faqat import sanasidan +28 kungacha bor edi va boshqa
hech qachon uzaytirilmasdi.

**Ildiz sabab.** `regenerateOccurrences` faqat reja yaratish, import aktivatsiyasi,
taklif qabuli va rollbackda chaqirilardi; o'qish yo'llari ufqni uzaytirmasdi.

**Qaror.** `ensureHorizonForPlan` — idempotent aylanuvchi ufq:
- faqat **mavjud eng oxirgi sessiyadan keyingi** sanalar yaratiladi;
- o'tmish, qayd yozilgan va foydalanuvchi ko'chirgan sessiyalar tegilmaydi;
- `occurrence_key` unikal bo'lgani uchun takroriy chaqiruv dublikat bermaydi;
- `/v1/today` va `/v1/occurrences` o'qishlarida chaqiriladi.

**O'zgargan fayllar**
- `server/src/db/horizon.ts` — yangi.
- `server/src/api/record-routes.ts` — o'qish yo'llariga ulandi.
- `server/test/integration/horizon.test.ts` — yangi (4 test).

**Test natijasi.** 4/4 o'tdi: 35 kundan keyin yangi sessiyalar keladi; ikkinchi chaqiruv
`skipped`; qayd va ko'chirilgan sana saqlanadi.

**Qolgan cheklov.** Ufq o'qishda uzayadi, alohida fon jarayoni yo'q. Ilova uzoq vaqt
ochilmasa, keyingi ochilishdagi birinchi `/v1/today` so'rovi biroz ko'proq ish qiladi.

---

## R8 · P1 — Serverdan o'chirilgan sessiya offline qaydlar navbatini to'sib qo'yadi · **tuzatildi**

**Tasdiqlash.** `test/integration/offline-stale.test.ts` — reviewdagi ikki qurilma ssenariysi
**haqiqiy DBda** yurgizildi (review uni faqat statik tahlilga asoslagan edi). Tuzatishdan oldin
3 testdan 3 tasi yiqildi: sync `404` qaytarib butun tranzaksiyani rollback qilardi va
batchdagi boshqa haqiqiy natija ham yo'qolardi.

**Ildiz sabab.** Ikki alohida qaror birga xato berardi:
1. `regenerateOccurrences` qaydsiz kelajak sessiyalarini **jismonan o'chirardi**;
2. `/v1/records/sync` bitta noma'lum sessiya uchun butun so'rovni `throw` qilardi.

**Qaror.**
- Sessiya endi **arxivlanadi** (`archived_at`), o'chirilmaydi. Reja qayta hosil bo'lganda
  o'sha kalit qaytsa, arxiv bekor qilinadi.
- Sync **har yozuvni alohida** baholaydi: `applied` / `duplicates` / `rejected` / `conflicts`.
  Bitta yaroqsiz yozuv qolganlarini to'smaydi.
- Arxivlangan sessiyaga qayd kelsa, u **jim tashlanmaydi**: sessiya tiklanadi va
  `has_conflict=true` bilan foydalanuvchiga ko'rinadigan to'qnashuvga aylanadi.
- Boshqa hisobning sessiyasi ham faqat `rejected` bo'ladi — sabab umumiy
  (`occurrence_not_found`), mavjudlik oshkor qilinmaydi.

**Mobil tomoni.** `Repository.flush()` endi navbatdan faqat **hal bo'lgan** yozuvlarni
o'chiradi (`applied` + `duplicates` + `rejected`) va rad etilganlar sonini
`SyncStatus.rejected` orqali ko'rsatadi.

**O'zgargan fayllar**
- `server/src/db/plan-repo.ts` — o'chirish o'rniga arxivlash; qaytgan kalitda arxiv bekor.
- `server/src/api/record-routes.ts` — per-item natija, arxivdan tiklash, `rejected` ro'yxati.
- `server/src/db/stats-repo.ts`, `/v1/today`, `/v1/occurrences` — arxivlangan sessiyalar yashirin.
- `mobile/lib/data/repository.dart` — qisman muvaffaqiyatni to'g'ri ishlaydi.
- `server/test/integration/offline-stale.test.ts` (3 test), `mobile/test/local_db_test.dart` (1 test).

**Test natijasi.** Server 3/3, mobil 1/1 o'tdi. Mavjud izolyatsiya testi yangi
(qisman muvaffaqiyat) xulqqa moslandi va `stranger` uchun qayd yozilmasligi qo'shimcha tasdiqlandi.

**Qolgan cheklov.** Ikki haqiqiy qurilma bilan emulatorda sinalmadi; ssenariy server
darajasida ikki mijoz sifatida takrorlandi.

---

## R7 · P2 — Birinchi reja tahriridan so'ng amal kelib chiqishi yo'qoladi · **tuzatildi**

**Tasdiqlash.** `test/integration/provenance.test.ts` — tuzatishdan oldin 4 testdan 3 tasi
yiqildi: bitta maydon tahriridan keyin `origin_id` `null` bo'lardi va MCP `get_action_sources`
kelib chiqishni topolmasdi.

**Ildiz sabab.** `loadSnapshot` `origin_id` ni umuman o'qimasdi, `createVersion` esa
yangi qatorlarga yozmasdi. Import faollashtirilgandan keyin bir martalik `UPDATE` bilan
qo'yilardi va keyingi versiyalarga ko'chmasdi.

**Qaror.** `originId` snapshot modelining bir qismi bo'ldi va versiyalar orasida ko'chadi.
Operatsiyalar uni **o'zgartira olmaydi** (`update_action.fields` va `add_action.action`
sxemalaridan chiqarilgan) — kelib chiqish AI yoki qo'lda tahrir bilan qayta yozilmaydi.

**O'zgargan fayllar**
- `server/src/domain/types.ts` — `originId` maydoni.
- `server/src/domain/plan-ops.ts` — operatsiyalardan chiqarildi.
- `server/src/db/plan-repo.ts` — o'qishda va yozishda ko'chadi.
- `server/src/ai/import-service.ts` — origin endi yaratish paytida qo'yiladi.
- `server/test/integration/provenance.test.ts` — yangi (4 test).

**Test natijasi.** 4/4 o'tdi: tahrir, rollback, AI taklifi va MCP `get_action_sources`.

---

## Qo'shimcha topilma (reviewda yo'q) — qisman tahrir maydonlarni tozalab ketardi · **tuzatildi**

R7 ustida ishlayotganda chiqdi. `update_action.fields` sxemasi `actionDefinitionInput.partial()`
dan qurilgan edi. Zodda `.partial()` `.default()` ni olib tashlamaydi, shuning uchun parse
natijasida **berilmagan** maydonlar ham default qiymat bilan paydo bo'lardi:
`howSteps: []`, `trackedMetrics: []`, `whyIsAiGuess: false`, `lockedByUser: false`,
`evidenceClaimIds: []`.

Natijada faqat `durationMin` ni o'zgartirgan tahrir amalning **qadamlarini, o'lchovlarini va
qulflangan bayrog'ini jimgina tozalab** ketardi.

**Qaror.** Maydon sxemasi ikkiga ajratildi: `actionDefinitionInput` (yaratish — defaultlar
o'rinli) va `actionPatchFields` (qisman tahrir — defaultsiz). `decideProposal` va
`createProposal` endi operatsiyalarni **qayta validatsiya** qiladi, shuning uchun bazadagi
eski yoki funksiya to'g'ridan-to'g'ri chaqirilgan holat ham himoyalangan.

**Test.** `test/unit/plan-ops.test.ts` — 3 yangi test: `durationMin` tahriri `howSteps`,
`trackedMetrics`, `minimalVariant`, `plannedQuantity` ni saqlaydi; `lockedByUser` tushib
qolmaydi; `originId` operatsiya orqali o'zgarmaydi.

---

## R10 · P2 — AI limiti xarajatni to'xtatmaydi · **tuzatildi**

**Tasdiqlash.** `test/integration/ai-quota.test.ts` — provayder chaqiruvlari sanaladi.
Tuzatishdan oldin 5 testdan 4 tasi yiqildi: limit tugaganda ham `complete` bir marta
chaqirilardi; import umuman hisobga kirmasdi; parallel 6 so'rovda 6 marta chaqirilardi.

**Ildiz sabab.** `checkAndCountUsage` **provayder javobidan keyin** chaqirilardi, tekshirish
va oshirish alohida edi, import esa bu yo'ldan o'tmasdi.

**Qaror — `src/ai/quota.ts`:**
- `reserveAiRequest(userId, kind)` tashqi chaqiruvdan **oldin** kvotani band qiladi;
  kunlik hisob `pg_advisory_xact_lock(user+sana)` ostida o'qiladi va oshiriladi, shuning
  uchun parallel so'rovlar bir xil "qolgan" qiymatni ko'rmaydi.
- `recordAiTokens(...)` javobdan keyin haqiqiy tokenlarni yozadi.
- **Rezervatsiya siyosati:** provayderga chiqib bo'lmasa (tarmoq/klient xatosi) rezervatsiya
  qaytariladi; chaqiruv bo'lib, javob sxemadan o'tmasa — qaytarilmaydi, chunki so'rov
  allaqachon xarajat qilgan.
- Chat, haftalik sharh va **import** bitta xizmatdan foydalanadi.
- Limit tugaganda haftalik sharh `503` bermaydi: statistika qaytadi, `aiAvailable=false`.

**Test natijasi.** 5/5 o'tdi, jumladan parallel 6 so'rovda aniq 2 ta chaqiruv
(qolgan kvota 2 bo'lganda) va limitning oshib ketmasligi.

---

## R11 · P2 — Bir marta yiqilgan importni qayta urinish mumkin emas · **tuzatildi**

**Tasdiqlash.** `test/integration/import-retry-edit.test.ts` — birinchi urinishda provayder
xato beradi, so'ng tuzatiladi va ayni matn qayta yuboriladi. Tuzatishdan oldin ikkinchi
urinish `failed` sessiyani darhol qaytarardi va matn bloklanib qolardi.

**Ildiz sabab.** Hujjat dedupe'si (`content_hash`) bilan **ishlov berish urinishi**
bir xil narsa deb qaralgan edi.

**Qaror.** Ikkalasi ajratildi: xom hujjat baribir yagona, lekin oxirgi sessiya `failed`
bo'lsa — ayni hujjat uchun qayta ishlanadi. Holat almashuvi shartli
(`update ... where status='failed'`), shuning uchun **parallel qayta urinish**
ikki marta ishlamaydi. Muvaffaqiyatli sessiya avvalgidek dublikat sifatida qaytadi.

**Test natijasi.** 2/2 o'tdi; xom hujjat bittaligicha qoladi va dublikat reja yaratilmaydi.

---

## R12 · P2 — Importni tasdiqlashdan oldin haqiqiy tuzatish oqimi yo'q · **tuzatildi**

**Tasdiqlash.** Bir xil test faylida 3 ta test: tuzatish, noma'lum kalit, parchani bog'lash.
Tuzatishdan oldin 2 tasi yiqilgan edi.

**Qaror.**
- `activateDecisions.editedActions` — `stableKey` + domen sxemasi bilan tekshiriladigan
  maydonlar (`actionPatchFields`). Tuzatish **faollashtirishdan oldin** qo'llanadi,
  shuning uchun noto'g'ri qiymat hech bir faol sessiyaga tushmaydi (test buni tekshiradi).
- Noma'lum `stableKey` → `400`, jim tashlanmaydi.
- `link_to_action` uchun `actionKey` majburiy va mavjud amalga tegishli bo'lishi shart.
- Mobil UI: har amal kartasida **Tahrirlash** (nom, davomiylik, vaqt, hafta kunlari) va
  parcha uchun **amal tanlagich**. Tuzatilgan amal "Tuzatildi" belgisi bilan ko'rinadi.

**O'zgargan fayllar**
- `server/src/ai/import-service.ts`, `server/src/domain/types.ts`.
- `mobile/lib/ui/plan/import_review_screen.dart`, `mobile/lib/l10n/strings.dart`.
- `server/test/integration/import-retry-edit.test.ts` (5 test, R11 bilan birga).

**Qolgan cheklov.** Tahrirlash nom, davomiylik, vaqt va hafta kunlarini qamraydi;
qadamlar (`howSteps`) va batafsil miqdor muharriri hali yo'q — `docs/backlog.md` §B3 bilan birga.

---

## R9 · P2 — Eslatmalar funksiyasi asosiy oqimga ulanmagan · **tuzatildi**

**Tasdiqlash.** Review haq edi: `scheduleActionReminder` va `applyQuietHours` ning
`mobile/lib` ichida chaqiruvchisi yo'q edi, response handler ulanmagan edi.

**Qaror.** Rejalashtirish mantig'i sof funksiyaga ajratildi va to'liq test qilindi,
platforma qismi esa uning atrofida turadi.

- `mobile/lib/notifications/reminder_plan.dart` — **sof**: `buildReminderPlan`
  (lead vaqti, jim vaqtlar, qayd etilgan/dam/vaqtsiz sessiyalarni chiqarish, tartib, cheklov)
  va `reminderIdFor` (barqaror 31-bitli ID).
- `mobile/lib/notifications/reminders.dart` — `sync(plan)`: rejadagi bo'lmagan signallarni
  bekor qiladi, qolganini qo'yadi. ID barqaror bo'lgani uchun **idempotent**.
  `onDidReceiveNotificationResponse` + `getNotificationAppLaunchDetails` ulanib,
  bosilgan bildirishnoma aynan o'sha amalni ochadi; `snooze` 15 daqiqaga suradi.
- `mobile/lib/state/reminder_service.dart` — `syncReminders(ref)`: ruxsat holatini
  yangilaydi, sozlamalarni (offline uchun keshlangan) o'qiydi, keyingi 7 kun sessiyalaridan
  reja tuzadi va OS bilan moslaydi. Ruxsat rad etilgan bo'lsa hamma signal bekor qilinadi.
- Chaqiruv joylari: ilova ochilganda va fon'dan qaytganda, qayddan keyin,
  "Bugunni moslash"dan keyin, taklif qabulidan keyin, import faollashtirilgandan keyin,
  eslatma sozlamasi o'zgarganda va ruxsat berilganda.
- Sozlamalar ekrani rejalashtirilgan signallar sonini ko'rsatadi.

**Test natijasi.** `mobile/test/reminder_plan_test.dart` — **12 test** o'tdi:
jim vaqtlar (yarim tundan o'tadigan oraliq ham), lead vaqti, qayd etilgan/dam/vaqtsiz
sessiyalarni chiqarish, o'tib ketgan vaqt, kanal o'chirilgani, ID barqarorligi,
tartib va cheklov. `flutter analyze` toza, `flutter test` 44 test.

**Qurilmada tekshirildi** (Pixel_7 emulatori, Android 16 / API 36):

1. Ruxsat so'ralmagan holat "rad etilgan" deb ko'rsatilmaydi — `Ruxsat berish` tugmasi
   baribir chiqadi va OS dialogini ochadi (`docs/screenshots/12-reminders.png` dan oldingi holat).
   *Bu ham shu bosqichda topilgan xato edi: `areNotificationsEnabled()` "hali so'ralmagan"ni
   "rad etilgan" deb qaytarardi. Endi uchinchi holat (`unknown`) saqlanadi.*
2. Ruxsat berilgach holat "Eslatmalar yoqilgan"ga o'tadi va rejalashtirilgan signallar soni
   ko'rinadi (`12-reminders.png`).
3. Signal haqiqatan **yondi**: `dumpsys notification` da `channel=daily_action`, ikkita amal
   tugmasi va `contentIntent … startActivity`. Ekranda: **"Stride · now — Nonushta —
   15:40 · 15 daqiqa"**, tugmalar **Boshlash** va **Keyinga surish** (`13-notification.png`).
4. Bildirishnoma bosilganda **aynan o'sha amal** ochildi: "Nonushta · 15:40 · 15 daqiqa ·
   Ovqatlanish" (`14-notification-opens-action.png`).

**Qolgan cheklov.**
- `snooze` (Keyinga surish) tugmasi va qayta ishga tushirishdan keyin tiklanish (BOOT_COMPLETED)
  qurilmada bosib sinalmadi.
- Batareya tejash rejimi va Doze holatida kechikish sinalmadi.
- **Muhim xulq:** Android'da ilovani *force-stop* qilish uning barcha alarmlarini bekor qiladi.
  Sinov davomida shu kuzatildi: force-stopdan keyin signal yonmadi, ilova oddiy tarzda fonga
  o'tkazilganda esa yondi. Bu platforma xulqi; ilova keyingi ochilishida `syncReminders`
  qayta rejalashtiradi.
- `androidScheduleMode: inexactAllowWhileIdle` tanlangani uchun signal daqiqasiga aniq
  kelmaydi (sinovda ~1–2 daqiqa kechikdi). Bu ataylab: aniq vaqtli signal alohida
  Android ruxsatini talab qiladi va mahsulot hujjatida "daqiqasiga aniq" va'da berilmagan.


---

## Yakuniy holat

| Topilma | Ustuvorlik | Holat | Regression testi |
|---|---|---|---|
| R1 · MCP tokeni /v1 yuzasida | P1 | tuzatildi | `security.test.ts` (6) |
| R2 · AI ruxsatlari barcha yo'llarda | P1 | tuzatildi | `ai-consent.test.ts` (6) |
| R3 · «Faqat bugun» doirasi | P1 | tuzatildi | `proposal-scope.test.ts` (4) |
| R4 · Import bosqich bog'lanishi | P1 | tuzatildi | `import-phase.test.ts` (3) + `import.test.ts` (2) |
| R5 · Qoralama bosqich sessiyalari | P1 | tuzatildi | `schedule.test.ts` (3) |
| R6 · Aylanuvchi ufq | P1 | tuzatildi | `horizon.test.ts` (4) |
| R7 · Kelib chiqish yo'qolishi | P2 | tuzatildi | `provenance.test.ts` (4) |
| R8 · Offline navbatning to'silishi | P1 | tuzatildi | `offline-stale.test.ts` (3) + `local_db_test.dart` (1) |
| R9 · Eslatmalar ulanmagani | P2 | tuzatildi | `reminder_plan_test.dart` (12) + qurilma sinovi |
| R10 · AI limiti xarajatni to'xtatmasligi | P2 | tuzatildi | `ai-quota.test.ts` (5) |
| R11 · Yiqilgan importni qayta urinish | P2 | tuzatildi | `import-retry-edit.test.ts` (2) |
| R12 · Importda tuzatish oqimi | P2 | tuzatildi | `import-retry-edit.test.ts` (3) |
| **+** Qisman tahrir maydonlarni tozalashi | — | tuzatildi | `plan-ops.test.ts` (3) |
| **+** Ruxsat "so'ralmagan"ni "rad etilgan" deb ko'rsatishi | — | tuzatildi | qurilma sinovi |

**Testlar:** server `122` (avval `74`), mobil `44` (avval `31`). `tsc --noEmit` va
`flutter analyze` toza.

**Ma'lumotlar bazasi.** Uchta yangi migratsiya qo'shildi (`002`, `003`); mavjud jadvallar
va ma'lumot o'chirilmadi. Testlar alohida `stride_test` bazasida ishlaydi.

### Muhit cheklovi

Birinchi yurishda emulatorning `system_server` jarayoni ikki marta ANR bo'lib qayta ishga
tushdi va `adb input` buyruqlari uzildi. Ikkinchi yurish (emulator qayta ishga tushirilgandan
keyin) to'liq bajarildi; yuqoridagi qurilma natijalari o'sha yurishdan.

### Reviewdagi kuzatuvlar bo'yicha izoh

- **«Qamrov 100% barcha ishlar tugaganini anglatmaydi»** — to'g'ri va ataylab shunday:
  `expectedRecords` ga faqat qayd KUTILAYOTGAN sessiyalar kiradi (o'tgan va qaydsiz),
  bugungi hali bajarilmagan ish `planned` bucketida qoladi. Ekranda davr, birlik va
  `recordedCount/expectedRecords` nisbati ochiq ko'rsatiladi.
- **«stats.ts testlari o'tishi ma'lumot to'g'riligini kafolatlamaydi»** — to'g'ri edi:
  R3–R6 aynan noto'g'ri sessiya hosil qilardi. Endi ularning har biri uchun sessiya
  generatsiyasi darajasida test bor.

---
---

# Ikkinchi review (`stride-code-review-round2.md`, HEAD `99cc438`)

7 ta topilma (S1–S7). Tartib reviewda ko'rsatilganidek: **S1/S2/S3 → S4/S5 → S6 → S7.**

## S1 · P1 — Sog'liq ruxsati sukut bo'yicha yoqilgan edi · **tuzatildi**

**Tasdiqlash.** `test/integration/consent-boundary.test.ts` — talabga mos
`DEFAULT_CONSENTS.health_records === false` testi yiqildi, yangi hisob ham `true` bilan
yaratilardi, `loadConsents` da yo'q qiymat ham `true` ga aylanardi.

**Ildiz sabab — men qilgan xato.** R2 ni tuzatishda ruxsat *qo'llanishini* to'g'riladim, lekin
standart qiymatni `true` ga o'zgartirdim va mavjud testni shunga moslashtirdim. Bu talabni
bajarish emas, talabdan chekinish edi. Review haq.

**Qaror.** Standart qiymat `health_records: false` ga qaytarildi (mahsulot rejasi §10).
Testlar ham **to'g'ri talabga** qaytarildi — `ai.test.ts` dagi kutilma va `import.test.ts`
dagi `granted` ro'yxati endi `['profile']`.

Ruxsatsiz AI imkoniyati cheklanishi **yashirilmaydi, tushuntiriladi**:
- `POST /v1/ai/chat` va `GET /v1/ai/context` javoblarida `withheldFromAi` qaytadi;
- AI ekranida "AI bu qismlarni ko'rmayapti: …" kartasi chiqadi va bosilganda
  ulashish sozlamalariga olib boradi;
- "AI men haqimda nimalarni biladi?" ekranida endi doiralarni to'g'ridan-to'g'ri
  yoqish mumkin, har biri uchun nima ochilishi yozilgan.

**O'zgargan fayllar:** `server/src/ai/consent.ts`, `chat-service.ts`,
`mobile/lib/ui/ai/ai_screen.dart`, `ai_context_screen.dart`, `l10n/strings.dart`,
`server/test/integration/ai.test.ts`, `import.test.ts`.

**Test:** `consent-boundary.test.ts` S1 bo'limi 3/3.

## S2 · P1 — Migratsiyadan oldingi chat tarixi qaytardi · **tuzatildi**

**Tasdiqlash.** `'{}' <@ <har qanday>` SQL da doim rost. `002` mavjud barcha xabarlarga
bo'sh massiv bergan edi, shuning uchun yangilanishgacha yozilgan xabarlar barcha ruxsatlar
o'chiq bo'lsa ham kontekstga kirardi. Regression test yiqildi.

**Qaror — ikki qatlam:**
1. **Forward migratsiya `004`**: mavjud bo'sh qatorlar `array['legacy_unknown']` bilan
   belgilanadi. Bu doira hech qachon berilmaydi, shuning uchun ular odatda chiqmaydi;
   **barcha mazmun doiralari** (`profile`, `health_records`, `spiritual`) yoqilgan holatdagina
   kiritiladi — u holda yashiriladigan narsaning o'zi yo'q.
2. **Runtime himoyasi**: yangi kod hech qachon bo'sh massiv yozmaydi — ruxsat bo'lmasa
   `['none']` yoziladi. O'qishda `cardinality(context_scopes) > 0` sharti bor, shuning uchun
   **migratsiya qo'llanmagan bazada ham** eski qatorlar kontekstga tushmaydi.

**Test:** 3 ta — migratsiyasiz baza, migratsiyadan keyin ruxsatsiz, migratsiyadan keyin
to'liq ruxsat bilan. `004` ning aynan SQL fayli test ichida qo'llanadi (upgrade yo'li).

**Qolgan cheklov.** Eski xabarlarning haqiqiy doiralari tiklab bo'lmaydi — ular faqat
to'liq ruxsatda ishlatiladi. Ma'lumot o'chirilmadi.

## S3 · P1 — Yashirilgan sohaning bosqich nomlari va rad etish qoidalari chiqardi · **tuzatildi**

**Tasdiqlash.** Faqat `actions` filtrlangan edi. `MAXFIY-NAMOZ-BOSQICHI` nomli bosqich va
`update_action:maxfiy-namoz` rad etish kaliti spiritual ruxsati o'chiq bo'lsa ham promptda
qolardi. 2 ta regression test yiqildi.

**Qaror.**
- **Bosqichlar:** bosqichdagi barcha amallar yashirilgan bo'lsa, bosqichning o'zi ham
  promptga kirmaydi. Aralash bosqich (ochiq amali bor) qoladi. Yashirilgan bosqichlar soni
  `withheld` ga qo'shiladi.
- **Rad etish qoidalari:** `pattern_key` ning oxirgi segmenti amal kaliti; faqat
  ko'rinadigan amallar kaliti qoladi. Reja umuman yuklanmagan bo'lsa hech biri yuborilmaydi.

**Test:** 3 ta (yashirish, rad etish kalitlari, ruxsat berilganda ikkalasi ham ko'rinishi).

**Qolgan cheklov (ochiq yozaman).** Hech qanday amal biriktirilmagan bosqich (0 ta amal)
saqlanadi — uning nomidan sohani aniqlab bo'lmaydi, lekin nazariy jihatdan nom o'zi
mazmun oshkor qilishi mumkin. Bu holat hozircha filtrlanmaydi.

## S4 · P1 — Bitta sessiyani uzoqqa ko'chirish ufqni to'xtatardi · **tuzatildi**

**Tasdiqlash.** `test/integration/horizon.test.ts` ga 3 ta test qo'shildi. Ko'chirish
ssenariysi yiqildi: `nonushta` sessiyasi +71 kunga ko'chirilgach, `max(scheduled_date)`
undan olingani uchun `ensureHorizonForPlan` `skipped=true` qaytardi va kundalik amallar
yaratilmadi.

**Ildiz sabab.** Ufq qamrovi **sessiya sanalaridan** hisoblanardi. Foydalanuvchi harakati
(ko'chirish) va reja mazmuni (kelajakdagi `once` amal) qamrov o'lchovini buzardi.

**Qaror — qamrov sessiya sanalaridan ajratildi:**
- Migratsiya `005`: `plans.generated_through date`. `regenerateOccurrences` uni har
  generatsiyadan keyin oldinga suradi.
- `ensureHorizonForPlan` shu markerdan boshlaydi, `scheduled_date` dan emas.
- **Ta'mirlash yo'li:** qamrov ichida sessiyalar yetishmasa (tashqaridan o'chirilgan yoki
  eski bo'shliq), `max(original_date)` bo'yicha aniqlanadi va idempotent to'ldiriladi.
  `original_date` ishlatiladi — ko'chirish bu hisobni siljitmaydi.

**Test natijasi.** 7/7 o'tdi: ko'chirilgan sessiya (+71 kun) ufqni bloklamaydi va o'z
sanasida qoladi; kelajakdagi `once` amal bloklamaydi; bo'shliq to'ldiriladi; bir kunlik
chetlanish (override) va qaydlar saqlanadi; takroriy chaqiruv dublikat bermaydi.

**Qolgan cheklov.** Sana-bog'liq (`date_bound`) amallar uchun sessiyalar faqat namoz
jadvali kiritilgan kunlarda yaratiladi — bu ataylab; jadval keyinroq qo'shilsa,
ta'mirlash yo'li ularni keyingi generatsiyada to'ldiradi.

## S5 · P2 — Bir kunlik tuzatish boshqa takliflarni eskirtirardi · **tuzatildi**

**Tasdiqlash.** `proposal-scope.test.ts` ga 2 ta test. Birinchisi yiqildi: `today`
doirasidagi taklif qabul qilingach (reja versiyasi o'zgarmasa ham) boshqa kutayotgan
taklif `stale` bo'lib qolardi.

**Ildiz sabab.** Tranzaksiyadan keyingi callback har qanday `accepted` natijadan keyin
shartsiz `update ... set status='stale' where status='pending'` yuborardi.

**Qaror.** Endi ikkita shart:
1. faqat `appliedAs === 'plan_version'` bo'lganda ishlaydi (chetlanish versiyani
   o'zgartirmaydi — boshqa takliflarga umuman tegmaydi);
2. faqat bazasi **endi joriy versiyaga mos kelmaydigan** takliflar eskiradi, shuning uchun
   qabul qilingandan keyin yangi versiyaga asoslanib yaratilgan taklif xato eskirtirilmaydi.

**Test natijasi.** 6/6 o'tdi.

**Qolgan cheklov.** Ikki `today` chetlanishi bir kunda bir amalga zid qiymat qo'ysa,
oxirgisi ustun keladi — chetlanishlar orasidagi to'qnashuv qoidasi hali yo'q
(`docs/backlog.md` ga qo'shildi).

## S6 · P1 — Yetti kunlik eslatma rejasi uchun sessiyalar yuklanmasdi · **tuzatildi**

**Tasdiqlash.** Review haq edi: `syncReminders` faqat `db.occurrencesBetween` dan o'qirdi,
`Repository.range` ning esa `mobile/lib` da chaqiruvchisi yo'q edi. Odatiy UI faqat
bugungi kunni keshga oladi, shuning uchun toza o'rnatish yoki importdan keyin **ertangi
sessiyalar uchun hech qachon signal yozilmasdi**.

**Qaror.**
- `buildReminderSyncPlan(repo, db, now, days)` — kerakli oynani **serverdan yuklaydi**
  (`Repository.range`, u javobni lokal bazaga keshlaydi), keyin reja tuzadi.
  Tarmoq bo'lmasa `range` keshdan qaytaradi, shuning uchun offline holatda ham ishlaydi.
- Sozlamalar ham keshlanadi (`reminder_settings` kaliti) — offline holatda jim vaqtlar
  va lead qiymati saqlanadi.
- **Poyga bartaraf etildi:** `syncReminders` kerakli oynani o'zi yuklagani uchun
  Bugun ekranining async yuklashi bilan poygalashmaydi; shell callback'i ham tartib bilan
  (`flush → syncReminders → pending notification`) ishlaydi.

**Test:** `mobile/test/reminder_sync_test.dart` — 3 test:
bo'sh lokal bazada ertangi sessiya uchun reja tuziladi va `/v1/occurrences` chaqiriladi;
offline holatda kesh ishlatiladi; keshlangan jim vaqtlar offline'da ham qo'llanadi.

**Qurilmadagi qabul testi — bajarildi (2026-09-22, `emulator-5554`).**
Reviewda so'ralgan ssenariy aynan shu tartibda yurgizildi:

1. Yangi hisob; serverda **faqat ertangi** amal: `once 2026-09-22 00:20`, lead 10 daqiqa,
   jim vaqtlar o'chirilgan. Bugunga birorta sessiya yo'q.
2. `adb shell pm clear uz.stride.app` — lokal SQLite bo'sh, token yo'q.
3. Kirish. Bugun ekrani bo'sh: "Bugunga rejalangan amal yo'q"
   (`docs/screenshots/16-s6-today-empty.png`), ya'ni bugungi keshda hech narsa yo'q.
4. OS darajasidagi dalil — `dumpsys alarm`:
   `RTC_WAKEUP origWhen=2026-09-22 00:10:00.000 ...
   uz.stride.app/com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver`.
   Sozlamalar › Eslatmalar: "Rejalashtirilgan signallar: 1"
   (`docs/screenshots/15-s6-reminders-scheduled.png`).
   Tuzatishgacha bu qiymat 0 bo'lardi, chunki ertangi sessiya keshda yo'q edi.
5. Ilova **HOME** tugmasi bilan fonga qo'yildi (force-stop ishlatilmadi), jarayon tirik qoldi.
6. 00:11:45 da bildirishnoma keldi: "Ertangi tungi amal · 00:20 · 10 daqiqa",
   `channel=daily_action`, "Boshlash" / "Keyinga surish" amallari bilan
   (`docs/screenshots/17-s6-reminder-fired.png`).

Vaqt farqi (00:10 rejalashtirilgan → 00:11 kelgan) `window=+12m2s595ms` — Androidning
aniq bo'lmagan signali; ilova `exact alarm` ruxsatini so'ramaydi, shuning uchun bu kutilgan xulq.

**Qolgan cheklov.** Test emulyatorda bajarildi. Doimiy ishlaydigan `boot`, batareya
optimizatsiyasi va uzoq muddatli snooze xulqi haqiqiy telefonda hali kuzatilmagan.

## S7 · P2 — Rad etilgan offline qaydlarning mazmuni yo'qolardi · **tuzatildi**

**Tasdiqlash.** Review haq edi: `rejected` clientEventId lar `settled` ga qo'shilib
outboxdan o'chirilardi, payload esa hech qayerda saqlanmasdi; `_rejected` va `_lastError`
faqat xotirada edi.

**Qaror — durable arxiv:**
- Lokal SQLite `failed_records` jadvali (schema v2, `onUpgrade` bilan): `kind`, to'liq
  `payload`, `reason`, `failed_at`.
- `flush()` rad etilgan yozuvlarni **avval arxivga ko'chiradi**, keyin navbatdan chiqaradi.
- `SyncStatus.failed` endi xotiradan emas, **bazadan** o'qiladi — ilova qayta ochilganda ham ko'rinadi.
- `Repository.retryFailed(id, occurrenceId?)` — qaydni o'zgartirmasdan yoki **boshqa
  sessiyaga bog'lab** qayta yuboradi; `discardFailed(id)` — foydalanuvchi tanlovi bilan o'chiradi.
- UI: Bugun ekranida ogohlantirish kartasi → `FailedRecordsSheet`: har qayd uchun mazmun,
  sabab, vaqt va uchta amal (qayta yuborish / boshqa sessiyaga bog'lash / o'chirish).

**Test:** `mobile/test/local_db_test.dart` — 2 test: rad etilgan qaydning mazmuni va
sababi saqlanishi; **ilovani yopib ochgandan keyin** ham turishi, boshqa sessiyaga
bog'lab qayta yuborilishi va o'chirilishi.

**Qolgan cheklov.** Arxivdagi qaydni **tahrirlash** (masalan miqdorni to'g'rilash) UI da
yo'q — hozircha faqat qayta bog'lash, qayta yuborish va o'chirish bor.

---

## Ikkinchi turning yakuniy holati

| Topilma | Ustuvorlik | Holat | Regression testi |
|---|---|---|---|
| S1 · Sog'liq ruxsati standart yoqiq | P1 | tuzatildi | `consent-boundary.test.ts` (3) |
| S2 · Eski chat tarixi qaytishi | P1 | tuzatildi | `consent-boundary.test.ts` (3) |
| S3 · Bosqich nomlari va rad etish kalitlari | P1 | tuzatildi | `consent-boundary.test.ts` (3) |
| S4 · Ko'chirilgan sessiya ufqni bloklashi | P1 | tuzatildi | `horizon.test.ts` (3) |
| S5 · Bir kunlik tuzatish takliflarni eskirtirishi | P2 | tuzatildi | `proposal-scope.test.ts` (2) |
| S6 · Eslatma oynasi yuklanmasligi | P1 | tuzatildi | `reminder_sync_test.dart` (3) + qurilmadagi qabul testi (`15`–`17` suratlar) |
| S7 · Rad etilgan qayd mazmunining yo'qolishi | P2 | tuzatildi | `local_db_test.dart` (2) |

**Testlar:** server `135` (birinchi turdan keyin `122`), mobil `48` (`44`).
`tsc --noEmit` va `flutter analyze` toza (2026-09-22 da qayta yurgizildi).

**Migratsiyalar:** `004` (eski chat scope'lari), `005` (`plans.generated_through`).
Mavjud jadval yoki ma'lumot o'chirilmadi. Mobil SQLite schema v1 → v2 (`onUpgrade`).

### Birinchi turdagi 12 bandning holati (qayta baholangan)

R1–R11 — **tuzatilgan** (yuqoridagi jadvalga qarang).
**R12 — qisman:** import tekshiruvida nom, davomiylik, vaqt va hafta kunlarini tuzatish bor;
**qadamlar (`howSteps`) va batafsil miqdor muharriri hali yo'q** — `docs/backlog.md` §B3.
Uni to'liq yopilgan deb ko'rsatmayman.

### Qo'shimcha topilma (2026-09-22) — kalendarga bog'liq testlar

S6 ni qurilmada tekshirgandan keyin to'liq server to'plamini qayta yurgizdim: **4 ta test yiqildi**
(`ai-consent.test.ts`, xato: `occurrence topilmadi: ertalabki-kuch-mashqi`).

**Ildiz sabab.** Namuna rejada mashq `weekly [1,3,5]` (Du/Chor/Ju). Testlar bugungi sessiyani
yozishi kerak edi, shuning uchun ular faqat shu uch kunda o'tardi. Sana 21-sentabr (dushanba)
dan 22-sentabrga (seshanba) o'tgani uchun yiqildi. Mahsulot xatosi emas — test mo'rtligi,
lekin natijani ishonchsiz qiladi.

**Tuzatish.** `importWithDailyExercise` — namuna JSON dagi mashq jadvalini testda kunlik qilib
import qiladi, shuning uchun natija kalendar kuniga bog'liq emas. Testning maqsadi saqlandi:
tekshirilayotgan narsa hamon **mashq (`health_records`) sessiyasi** yozilgandagi AI konteksti.

**O'zgargan fayl:** `server/test/integration/ai-consent.test.ts` (faqat test).

**Natija:** server `135/135`, mobil `48/48`, `tsc --noEmit` va `flutter analyze` toza
(seshanba kuni qayta yurgizildi).

# Uchinchi review tuzatishlari (`stride-code-review-round3.md`)

3 ta topilma (T1–T3). Har biri uchun avval xatoni ko'rsatadigan regressiya yozildi,
keyin tuzatildi. Integratsiya testlari faqat ajratilgan Docker test bazasida
(`stride-postgres`, 55432-port) yurgizildi — foydalanuvchining o'z bazasiga tegilmadi.

## T1 · P1 — Ufqni uzaytirish ko'chirilgan sessiyani arxivlardi · **tuzatildi**

**Tasdiqlash.** `horizon.test.ts` › "ko'chirilgan sessiya archived_at=null bo'lib qoladi"
yiqildi: `expected 2026-09-21T19:24:44.827Z to be null`. Review haq edi, mavjud testlar
faqat `scheduled_date` va `moved_count` ni tekshirgani uchun buni ko'rsatmasdi.

**Ildiz sabab.** `regenerateOccurrences` ikki ishni bitta funksiyada bajarardi:
(1) yangi sessiyalarni yaratish, (2) rejadan chiqqanlarini arxivlash. Arxivlash sharti
`scheduled_date >= effectiveFrom` edi, kalitlar esa **asl sanadan** tuziladi. Shuning uchun
uzoqqa ko'chirilgan sessiya (asl sanasi interval tashqarisida, ko'chirilgan sanasi ichida)
yangi kalitlar ro'yxatiga tushmasdi va arxivlanardi. Ufqni uzaytirish esa umuman
reja tahriri emas — u hech narsani arxivlamasligi kerak.

**Qaror.**
- `regenerateOccurrences(..., archiveStale)` — ufq yo'li (`ensureHorizonForPlan`) `false` beradi:
  qamrovning o'sishi hech qachon arxivlamaydi.
- Arxivlash sharti `original_date >= effectiveFrom` ga o'tkazildi — kalit qaysi sanadan
  tuzilgan bo'lsa, tanlov ham o'sha sana bo'yicha.

**O'zgargan fayllar:** `server/src/db/plan-repo.ts`, `server/src/db/horizon.ts`.

**Test:** `horizon.test.ts` — 2 yangi test: ko'chirilgan sessiya `archived_at=null` bo'lib qoladi,
`/v1/occurrences` javobida ko'rinadi, asl sanasi va `moved_count` saqlanadi, ayni vaqtda
yangi kundalik sessiyalar ham yaratiladi; nazorat testi: **reja tahriri** olib tashlangan
amalning kelajakdagi sessiyalarini hamon arxivlaydi.

## T2 · P1 — Interval javobi keshdagi tafsilotlarni o'chirardi · **tuzatildi**

**Tasdiqlash.** `mobile/test/occurrence_cache_test.dart` › "qisqa interval javobi bugungi
sessiyaning tafsilotlarini o'chirmaydi" yiqildi (`how_steps` bo'sh qoldi). Server tomonda
`occurrence-range.test.ts` eski kod bilan yiqilardi: `interval javobida 'how_steps' yo'q`.

**Ildiz sabab.** `/v1/occurrences` faqat `o.*`, `title`, `domain` qaytarardi.
`buildReminderSyncPlan` shu yo'lni ishlatadi, `cacheOccurrences` esa
`ConflictAlgorithm.replace` bilan to'liq qatorni almashtirardi — natijada eslatmalarni
yangilash bugungi sessiyaning yo'riqnomasi, miqdori, maqsadi, manbasi va qaydlarini
lokal keshdan o'chirardi.

**Qaror.**
- Serverda **yagona to'liq proyeksiya** (`OCCURRENCE_SELECT`) — `/v1/today` ham,
  `/v1/occurrences` ham aynan bir xil maydonlarni qaytaradi (chetlanishlar bilan birga).
- Mobil tomonda himoya: `ActionOccurrence.detailed` (javobda `how_steps`/`purpose` bormi)
  va `LocalDb._put` — tafsilotsiz javob faqat jadval ustunlarini yangilaydi, qolganini
  tegmaydi. Bu eski server bilan yangi ilova holatini ham qoplaydi.

**O'zgargan fayllar:** `server/src/api/record-routes.ts`, `mobile/lib/domain/models.dart`,
`mobile/lib/data/local_db.dart`.

**Test:** `server/test/integration/occurrence-range.test.ts` (2) —
interval javobida `how_steps`, `planned_quantity`, `purpose`, `origin_id`, `events` bor va
`/v1/today` bilan mos; chetlanish interval javobida ham qo'llanadi.
`mobile/test/occurrence_cache_test.dart` (2) — qisqa javob tafsilotlarni o'chirmaydi;
faqat intervaldan kelgan ertangi sessiya ham tafsilotli.

## T3 · P1 — Serverda olib tashlangan sessiya lokal eslatmada qolardi · **tuzatildi**

**Tasdiqlash.** `occurrence_cache_test.dart` › "serverda olib tashlangan sessiya keshdan va
eslatmadan chiqadi" yiqildi: muvaffaqiyatli bo'sh javobdan keyin ham eski sessiya keshda
qolib, eslatma rejasiga qaytadan kirardi.

**Ildiz sabab.** `Repository.range` faqat qo'shar/almashtirar, javobda yo'q qatorlarni
o'chirmasdi; qaytariladigan ro'yxat esa server javobi emas, butun lokal oraliq edi.

**Qaror.** `LocalDb.syncRange(from, to, list, keepIds)` — muvaffaqiyatli javob shu oraliqning
haqiqati: javobda yo'q sessiyalar keshdan chiqadi. `keepIds` = `busyOccurrenceIds()`
(navbatdagi qaydlar va saqlangan qoralamalar bog'langan sessiyalar) — ular o'chirilmaydi.
Tarmoq xatosida reconcile umuman bajarilmaydi, kesh tegilmaydi. `Repository.today` ham
shu yo'ldan o'tadi (ilgari kun bo'yicha to'liq `delete` qilardi).
`Reminders.sync` rejada yo'q pending signalni bekor qilgani uchun OS darajasidagi eski
signal ham o'chadi.

**O'zgargan fayllar:** `mobile/lib/data/local_db.dart`, `mobile/lib/data/repository.dart`.

**Test:** `occurrence_cache_test.dart` (3) — olib tashlangan sessiya keshdan ham, eslatma
rejasidan ham chiqadi; tarmoq xatosida kesh saqlanadi; navbatdagi qayd va qoralama
bog'langan sessiya o'chirilmaydi (`outbox` va `session_drafts` ham joyida qoladi).

## Uchinchi tur yakuni

| Topilma | Daraja | Holat | Dalil |
|---|---|---|---|
| T1 · Ufq uzayishi ko'chirilgan sessiyani arxivlashi | P1 | tuzatildi | `horizon.test.ts` (2 yangi) |
| T2 · Interval javobi tafsilotlarni o'chirishi | P1 | tuzatildi | `occurrence-range.test.ts` (2), `occurrence_cache_test.dart` (2) |
| T3 · Serverda yo'q sessiyaning eslatmada qolishi | P1 | tuzatildi | `occurrence_cache_test.dart` (3) |

**Testlar:** server `139` (135 → 139), mobil `53` (48 → 53).
`tsc --noEmit` va `flutter analyze` toza.

### Qurilmadagi tekshiruv (emulator-5554, 2026-09-22)

**T2 — bajarildi.** Yangi APK, toza o'rnatish, hisobda bugungi tafsilotli mashq
(`howSteps`, `plannedQuantity`, jihoz, yengilroq variant) va ertangi amal:
- ilova ochildi, eslatmalar sinxronlandi (interval yo'li ishladi), so'ng **tarmoq
  o'chirildi** — amal tafsiloti hamon lokal keshdan to'liq ko'rindi:
  "1. Yelka pressi · Rejada: 3x8", "2. Tortilish · 3x6", "Jihoz: Gantel",
  "Yengilroq variant" (`docs/screenshots/18-t2-offline-details.png`).
  Bu holatda server hali **eski qisqa** javobni qaytarardi — ya'ni mobil himoya
  (`detailed` + `_put`) qurilmada ishladi.
- server yangi kod bilan qayta ishga tushirilgandan keyin lokal bazada faqat
  intervaldan keladigan kunlar ham to'liq bo'ldi:
  `2026-09-23|[{"text":"Yelka pressi","quantity":"3x8"}…]|Yelka kuchini oshirish`
  (avval `[]` edi).

**T3 — bajarildi.** `POST /v1/plans/:id/edit` bilan ertangi amal rejadan olib tashlandi
(serverda `/v1/occurrences` javobida yo'q). Ilova oddiy fonga qo'yilib qaytarilgandan keyin:
- lokal bazada `ertangi-amal` qatori yo'q (faqat `bugungi-mashq` qoldi),
- OS darajasida uning signali bekor qilingan: `dumpsys alarm` da `07:50` yozuvi yo'qoldi,
  qolgan kundalik signallar joyida.

**Qurilmada bajarilmagan:** T1 — u faqat serverdagi SQL xulqi, haqiqiy PostgreSQL
integratsiya testi bilan qoplangan. Emulator sinov davomida bir marta yana sekinlashdi
("failed to attach", splash 30 soniya); shu oynada ilova jarayoni o'ldi va signallar
qayta yozilmadi. Emulator o'ziga kelgach oddiy ishga tushirishda signallar qayta
yozildi — bu emulator holati, kod xulqi emas. Oldingi ochiq bandlar (real AI kaliti,
real MCP mijozi, TalkBack, boot/batareya, release imzo) o'zgarmadi.
