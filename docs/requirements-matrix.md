# Talablar matritsasi

Sana: 2026-09-21 · Holatlar: **bajarilgan** · **qisman** · **tashqi shartga bog'liq** · **bajarilmagan**

> Fayl borligi o'zi bajarilganlik dalili emas. Har qator uchun test yoki amaliy tekshiruv ko'rsatilgan.
> Testlar: `server/` da **135 ta** (`npm test`), `mobile/` da **48 ta** (`flutter test`).
>
> **2026-09-21 yangilanishi.** Mustaqil review (`stride-code-review.md`) 12 ta topilma berdi.
> Hammasi tuzatildi; tafsilot va dalil `docs/review-fixes.md` da. Quyidagi holatlar
> shu reviewdan keyin qayta baholandi — ba'zilari "bajarilgan"dan pastga tushirildi.

## A. Majburiy funksional xususiyatlar (qurish topshirig'i)

| ID | Talab | Implementatsiya | Test / dalil | Holat |
|---|---|---|---|---|
| F1.1 | Maqsad→reja→versiya→bosqich→amal→sessiya→qayd→o'lchov→bilim→kelib chiqish→da'vo/manba→AI konteksti→taklif aloqalari | `server/migrations/001_core.sql` | `test/integration/import.test.ts` (to'liq zanjir yaratiladi va o'qiladi) | bajarilgan |
| F1.2 | Rejadagi va bajarilgan miqdor alohida | `action_definitions.planned_quantity` / `completion_events.actual_payload`; UI `session_screen.dart` | `import.test.ts` "reja, bilim kartalari…"; `today_widget_test.dart` | bajarilgan |
| F2.1 | Asl matn saqlanadi; obyekt uning parchasiga bog'lanadi | `raw_documents`, `origins.excerpt_start/end`, `import-service.ts` | `import.test.ts` (rawText tekshiriladi), `mcp.test.ts` (`get_action_sources` excerpt qaytaradi) | bajarilgan |
| F2.2 | Vazifa bo'lmagan mazmun bilim sifatida qoladi | `knowledge_cards` + `knowledge_links` | `import.test.ts` (2 ta karta, amalga bog'langan) | bajarilgan |
| F2.3 | Ajratilmagan/noaniq qismlar ko'rinadi | `domain/segments.ts` (deterministik), `import_review_screen.dart` | `test/unit/segments.test.ts` (4 test), `import.test.ts` (markdown importi) | bajarilgan |
| F2.4 | Tekshirish va **tuzatishdan** keyin faollashtirish | `activateDecisions.editedActions` + `ImportReviewScreen` tahrir oynasi | `import-retry-edit.test.ts` (3 test): tuzatilgan qiymat qo'llanadi, noto'g'ri qiymat sessiyaga tushmaydi, noma'lum kalit rad etiladi | **qisman** — nom/davomiylik/vaqt/hafta kunlari tuzatiladi; qadamlar va batafsil miqdor muharriri yo'q (`backlog.md` §B3) |
| F2.7 | Yiqilgan importni ayni matn bilan qayta urinish | `import-service.ts` — hujjat dedupe'si va ishlov berish urinishi ajratildi | `import-retry-edit.test.ts` (2 test) | bajarilgan |
| F2.8 | Amalning bosqichga bog'lanishi importda saqlanadi | `ai/schemas.ts` + `import-service.ts` | `import-phase.test.ts` (3 test), `import.test.ts` (2 test) | bajarilgan |
| F2.5 | Takroriy import dublikat yaratmaydi | `raw_documents` content_hash + `findOverlappingPlans` | `import.test.ts` "takroriy import…" (ikkala daraja) | bajarilgan |
| F2.6 | JSON formati versiyalangan | `jsonImport.strideImportVersion` | `import.test.ts` "JSON import versiyasi mos kelmasa to'xtaydi" | bajarilgan |
| F3.1 | Mashq oqimi: yondashuvlar bo'yicha haqiqiy natija | `session_screen.dart::_ExerciseBody` | `local_db_test.dart` (qoralama sets bilan saqlanadi/tiklanadi) | bajarilgan |
| F3.2 | Yarim sessiyani davom ettirish / qisman saqlash | `session_drafts` jadvali; `savePartial` tugmasi; `status='partial'` | `local_db_test.dart` "restart"; `sync.test.ts` statistika; `stats.test.ts` | bajarilgan |
| F3.3 | Ovqat, uyqu, ma'naviy amal oqimlari | `_NutritionBody`, `_SleepBody`, `_SpiritualBody` | `flutter analyze` + qo'lda ko'rib chiqish; avtomatik UI testi faqat mashq oqimida | qisman |
| F4.5 | Uzoq reja tahrirsiz davom etadi (aylanuvchi ufq) | `horizon.ts` + `plans.generated_through` (qamrov sessiya sanalaridan mustaqil) + bo'shliqlarni ta'mirlash | `horizon.test.ts` (7 test): 35 kun, idempotentlik, ko'chirilgan sessiya, kelajakdagi `once` amal, bo'shliq, override va qaydlarning saqlanishi | bajarilgan |
| F4.6 | Qoralama bosqich bajariladigan sessiya yaratmaydi | `domain/schedule.ts::phaseCovers` | `schedule.test.ts` (3 test) | bajarilgan |
| F5.6 | Taklif doirasi (`today` / `future_occurrences` / `phase_rule`) haqiqiy semantika | `domain/occurrence-override.ts`, `proposal-service.ts` | `proposal-scope.test.ts` (4 test) | bajarilgan |
| F3.4 | Uyqu yarim tundan o'tadi va bo'laklanadi | `domain/sleep.ts`, `sleep_segments` | `test/unit/dates.test.ts` (3 test), `sync.test.ts` "uyqu bo'laklari…" | bajarilgan |
| F4.1 | Oy/yil bosqichlari saqlanadi | `phases.horizon = long|mid|near` | `import.test.ts`, `plan_detail_screen.dart` | bajarilgan |
| F4.2 | Qoralama kelajak va tasdiqlangan sessiyalar farqlanadi | `phases.status = draft|confirmed`, UI chipi | `import.test.ts` (JSON `near` → confirmed) | bajarilgan |
| F4.3 | Sana o'tgani bilan yuklama avtomatik oshmaydi | `schedule.ts::phasesNeedingReview` faqat signal qaytaradi | `test/unit/schedule.test.ts` "muddati o'tgan bosqich…" | bajarilgan |
| F4.4 | AI ishlamasa ham qo'lda yaratish/tahrirlash | `POST /v1/plans`, `POST /v1/plans/:id/edit`; `ManualPlanScreen`, `ActionEditorScreen` | `proposal.test.ts` "eskirgan taklif…" (qo'lda tahrir ishlatiladi), `ai.test.ts` (AI o'chiq) | bajarilgan |
| F5.1 | Taklifda oldin/keyin, sabab, dalil, taxmin, doira, kuchga kirish sanasi | `change_proposals` + `diffSnapshots` + `ProposalScreen` | `proposal.test.ts`, `GET /v1/proposals/:id` diff qaytaradi | bajarilgan |
| F5.2 | Rad etish rejani o'zgartirmaydi | `decideProposal` reject shoxi | `proposal.test.ts` "rad etish rejani o'zgartirmaydi" | bajarilgan |
| F5.3 | Qabul qilish atomar yangi versiya yaratadi | `tx()` + optimistik `WHERE current_version_id = base` | `proposal.test.ts` "qabul qilish atomar…" | bajarilgan |
| F5.4 | Eskirgan versiyadagi taklif to'qnashuv beradi | `err.stalePlan` 409 + o'qishda qayta hisoblash | `proposal.test.ts` "eskirgan taklif…", "bir vaqtda ikki tasdiq" | bajarilgan |
| F5.5 | Rollback tarixiy qaydlarni o'chirmaydi | `rollbackToVersion` yangi versiya yaratadi | `proposal.test.ts` "rollback tarixiy bajarish qaydlarini o'chirmaydi" | bajarilgan |
| F6.1 | Saqlangan reja offline o'qiladi | `LocalDb.occurrencesFor` + `Repository.today`; kesh serverdagi holat bilan `LocalDb.syncRange` orqali moslanadi (T3), qisqa javob tafsilotlarni o'chirmaydi (T2) | `local_db_test.dart`, `occurrence_cache_test.dart` (5), `today_widget_test.dart` "offline holati…" | bajarilgan |
| F6.2 | Sessiya/qayd ilova qayta ochilganda tiklanadi | `session_drafts` | `local_db_test.dart` "sessiya qoralamasi…" (haqiqiy fayl, qayta ochish) | bajarilgan |
| F6.3 | Navbatdagi yozuv qayta yuborilganda dublikat bo'lmaydi | `unique(user_id, client_event_id)` | `sync.test.ts` "qayta yuborilgan navbat…", `local_db_test.dart` | bajarilgan |
| F6.4 | Zid qaydlar jim bosilmaydi | `has_conflict` + `ConflictSheet` + `/records/resolve-conflict` | `sync.test.ts` "zid qaydlar…", `today_widget_test.dart` | bajarilgan |
| F6.5 | MCP oxirgi sinxronlangan ma'lumot va vaqtni ko'rsatadi | `mcp/server.ts::syncInfo` | `mcp.test.ts` (`sync.note` tekshiriladi) | bajarilgan |
| F7.1 | Tushuntirish, import, vaqt chekloviga mos taklif, haftalik sharh | `ai/chat-service.ts`, `ai/import-service.ts` | `ai.test.ts` (5 test), `import.test.ts` | qisman — real provayder bilan tekshirilmagan |
| F7.6 | Mock adapter va namuna ma'lumot faqat demo/test rejimida | `ai/index.ts::mockAllowed`, `db/seed-demo.ts` | Qo'lda tekshirildi: `DEMO_MODE=false` bilan `/v1/ai/chat` → `503 ai_unavailable`, `/v1/plans` → `201` | bajarilgan |
| F7.7 | AI ishlamaganda asosiy reja ishlaydi | AI yo'llari alohida; domen AI ga bog'liq emas | Yuqoridagi qo'lda tekshiruv + `ai.test.ts` "AI ishlamasa ham haftalik statistika qaytadi" | bajarilgan |
| F7.2 | Statistikani deterministik kod hisoblaydi | `domain/stats.ts`; AI faqat matn yozadi | `ai.test.ts` "statistikani kod hisoblaydi — AI raqamni o'zgartira olmaydi" | bajarilgan |
| F7.8 | Kunlik AI chegarasi xarajatni to'xtatadi | `ai/quota.ts` — rezervatsiya chaqiruvdan oldin, advisory lock bilan | `ai-quota.test.ts` (5 test), jumladan parallel so'rovlar | bajarilgan |
| F7.3 | AI javobi sxema va domen qoidalaridan tekshiriladi | `chatProposalOut` → `planOps` → `applyOps` | `ai.test.ts` "sxemaga mos kelmagan javob…", "domen qoidasini buzgan…" | bajarilgan |
| F7.4 | Yangi o'zgarish rejaga to'g'ridan-to'g'ri yozilmaydi | Faqat `change_proposals` yaratiladi | `ai.test.ts` "AI taklifi darhol qo'llanmaydi", `mcp.test.ts` | bajarilgan |
| F7.5 | Tekshirilmagan da'vo belgilanadi | `unverified_claims`, `evidence_claims.strength` | `ai.test.ts` (`unverified_claims` uzunligi), `ProposalScreen` | bajarilgan |
| F8.1 | 5 ta MCP vositasi | `mcp/server.ts` | `mcp.test.ts` "vositalar ro'yxati…" (aynan 5 ta) | bajarilgan |
| F8.2 | Haqiqiy protokol serveri (REST nomlash emas) | `@modelcontextprotocol/sdk` Streamable HTTP | `mcp.test.ts` haqiqiy `Client` + `StreamableHTTPClientTransport` bilan ulanadi | bajarilgan |
| F8.3 | Autentifikatsiya, foydalanuvchi doirasi, ruxsat | OAuth 2.1 + PKCE, `access_grants.scopes`, `requireScope` | `mcp.test.ts` "PKCE noto'g'ri…", "ruxsat yetmasa…" | bajarilgan |
| F8.4 | Server foydalanuvchini autentifikatsiyadan oladi | Vositalarda `userId` argumenti yo'q | `mcp.test.ts` "boshqa foydalanuvchining planId si bilan…" | bajarilgan |
| F8.5 | Ulanishni bekor qilish | `DELETE /v1/connections/:id` | `mcp.test.ts` "ulanishni bekor qilish tokenni darhol ishlamas qiladi" | bajarilgan |
| F9.1 | bajarildi/qisman/o'tkazildi/ko'chirildi/dam/qayd yo'q farqlanadi | `domain/stats.ts` 7 bucket | `test/unit/stats.test.ts` (8 test), `sync.test.ts` | bajarilgan |
| F9.2 | Ko'chirilgan sessiya ikki marta sanalmaydi | `bucketOf` qoidasi + bitta qator | `stats.test.ts` "davr ichida ko'chirilgan…", "davrdan ko'chib chiqqan…" | bajarilgan |
| F9.3 | Ma'lumot qamrovi, birlik, davr ko'rinadi | `dataScope` + `coveragePct`; `ResultsScreen` | `sync.test.ts` "statistika qisman/qaydsiz/dam ni farqlaydi" | bajarilgan |
| F9.2b | Bir yurish ikki maqsadga hissa qo'shsa ham qayd bir marta sanaladi | `dedupeByOccurrence` `summarize`/`weeklySeries` ichida | `stats.test.ts` "takrorlangan occurrenceKey bir marta hisoblanadi" | bajarilgan |
| F9.4 | Bo'sh tarix uchun soxta grafik yo'q | `hasData=false` → `EmptyState` | `stats.test.ts` "bo'sh tarixda grafik nuqtalari yo'q" | bajarilgan |
| F10.1 | AI kontekstini ko'rish/tuzatish | `GET/POST/PATCH /v1/ai/context/facts`; `AiContextScreen` | `ai.test.ts` "AI kontekstiga faqat ruxsat berilgan faktlar kiradi" | bajarilgan |
| F10.2 | Ulashish ruxsatlari **barcha** AI yuborish yo'llarida | `ai/consent.ts` + `ai/context.ts`; chat, haftalik sharh, reja snapshot'i, **bosqich nomlari**, rad etish qoidalari va chat tarixi bitta filtrdan o'tadi. Standart: `health_records` va `spiritual` **o'chiq** | `ai-consent.test.ts` (6), `consent-boundary.test.ts` (9), `ai.test.ts` (4) | bajarilgan |
| F10.9 | Rad etilgan qaydlar yo'qolmaydi | Lokal `failed_records` jadvali + `FailedRecordsSheet` (qayta yuborish / boshqa sessiyaga bog'lash / o'chirish) | `local_db_test.dart` (2 test, restart bilan) | bajarilgan |
| F10.3 | Manba/kelib chiqish **reja tahriridan keyin ham** ochiladi | `originId` snapshot modelida; versiyalar orasida ko'chadi; operatsiyalar o'zgartira olmaydi | `provenance.test.ts` (4 test): tahrir, rollback, AI taklifi, MCP | bajarilgan |
| F10.4 | Eksport, o'chirish | `GET /v1/me/export`, `DELETE /v1/me` | Yo'llar mavjud; `security.test.ts` MCP tokeni ularga kira olmasligini tekshiradi. Mazmun to'g'riligi uchun avtomatik test yo'q | qisman |
| F10.5 | Backup/restore oqimi | Eksport JSON + JSON import (`strideImportVersion`) | To'liq restore (qaydlar bilan) amalga oshirilmagan | qisman |
| F10.6 | Maxfiy ma'lumot loglarga chiqmaydi | Fastify logger so'rov tanasini yozmaydi; xato ishlovchisi faqat xabar va URL | `api/util.ts` ko'rib chiqildi; avtomatik test yo'q | qisman |
| F10.7 | MCP tokeni hisob egasining yo'llariga kira olmaydi | `requirePrincipal(req, 'mobile')`; `/v1/*` faqat mobil token | `security.test.ts` (6 test) | bajarilgan |
| F10.8 | Eskirgan sessiya qaydi jim tashlanmaydi | Arxivlash + per-item sync natijasi | `offline-stale.test.ts` (3 test) | bajarilgan |
| F11.1 | Lokal eslatmalar, ruxsat oqimi, jim vaqtlar | `notifications/reminder_plan.dart` (sof mantiq), `reminders.dart` (OS bilan moslash), `state/reminder_service.dart` (chaqiruv joylari) | `reminder_plan_test.dart` (12 test), `reminder_sync_test.dart` (3 test) **+ qurilmada**: ruxsat dialogi, signal yonishi, bosilganda aynan o'sha amal ochilishi (`12`–`14`) va bo'sh lokal bazada **ertangi** amal uchun signal (`15`–`17`, S6 qabul testi) | bajarilgan |
| F11.5 | Bildirishnoma tegishli amalni ochadi | `Reminders.pendingOccurrenceId` + `AppShell._openPendingNotification` | Qurilmada tasdiqlandi: `14-notification-opens-action.png` | bajarilgan |
| F11.6 | Snooze, boot tiklash, batareya rejimi | `reminders.dart` snooze; manifestdagi BOOT_COMPLETED receiver | Kod bor; qurilmada bosib sinalmadi | qisman |
| F11.2 | Vaqt mintaqasi va qayta ishga tushirish | `users.timezone`, `localDate()`, BOOT_COMPLETED receiver | `dates.test.ts` "vaqt mintaqasi kun chegarasini siljitadi"; boot tiklash qurilmada tekshirilmagan | qisman |
| F11.3 | Namoz jadvali sana va manbaga bog'liq | `prayer_times` (unique per sana), `schedule_rule.kind='date_bound'` | `ai.test.ts` "sanali vaqt boshqa kunga ko'chirilmaydi", `schedule.test.ts` | bajarilgan |
| F11.4 | Avtomatik Instagram kuzatuvi V1 talabi emas | Amalga oshirilmagan (ataylab) | — | bajarilmagan (doira tashqarisida) |

## B. Mahsulot rejasi §13 — V1 qabul sinovlari

| ID | Talab | Test / dalil | Holat |
|---|---|---|---|
| P13-1 | Import maqsad, amallar, cheklovlar, manbalar, tekshiruv nuqtalarini yo'qotmaydi; ajratilmagan matn ko'rinadi | `import.test.ts` (2 test), `segments.test.ts` | bajarilgan |
| P13-2 | Bir xil import/so'rov rejani ikki marta yaratmaydi | `import.test.ts`, `sync.test.ts` | bajarilgan |
| P13-3 | Har amal ichidan qanday/nega/kelib chiqishi ochiladi | `ActionDetailScreen` + `GET /v1/origins/:id`; qurilma: `06-action-detail.png`, `07-source.png` (asl matn parchasi ko'rinadi) | bajarilgan |
| P13-4 | Yillik reja saqlanadi; qoralama va faol sessiyalar farqlanadi | `phases.horizon/status`; `import.test.ts` | bajarilgan |
| P13-5 | Ichki AI ham, MCP mijozi ham bitta rejani o'qiydi va izohli taklif beradi | `ai.test.ts` + `mcp.test.ts` (ikkalasi ham `change_proposals` ga yozadi) | bajarilgan |
| P13-6 | Rad → o'zgarmaydi; qabul → yangi versiya; qaytarish tarixni o'chirmaydi | `proposal.test.ts` (3 test) | bajarilgan |
| P13-7 | Eskirgan versiyaga yuborilgan o'zgarish yangi tahrirni bosmaydi | `proposal.test.ts` "eskirgan taklif…" | bajarilgan |
| P13-8 | Offline qayd keyin sinxronlanadi; MCP buni tushuntiradi | `local_db_test.dart` + `mcp.test.ts` (`syncInfo`) | bajarilgan |
| P13-9 | Qayd yo'q, qisman, dam olish grafiklarda farqlanadi | `stats.test.ts`, `sync.test.ts` | bajarilgan |
| P13-10 | Namoz vaqti boshqa kunlarga nusxalanmaydi; vaqt mintaqasi tekshiriladi | `ai.test.ts` (2 test), `dates.test.ts` | bajarilgan |
| P13-11 | AI manbasiz da'voni fakt deb belgilamaydi; importdagi buyruq ruxsatni o'zgartirmaydi | `ai.test.ts` (unverified claims), `import.test.ts` "import matnidagi buyruq…" | bajarilgan |
| P13-12 | Hisoblar izolyatsiyasi; ruxsatni bekor qilish, eksport, o'chirish | `sync.test.ts` (2 test), `mcp.test.ts` (2 test). Eksport/o'chirish yo'llari test bilan qoplanmagan | qisman |

## C. Mahsulot rejasi §15 — yangi qismlar uchun qabul mezonlari

| ID | Talab | Implementatsiya / dalil | Holat |
|---|---|---|---|
| P15-1 | Vazifa bo'lmagan paragraf topiladi va qayerda saqlangani ko'rinadi | `knowledge_cards` + `ImportReviewScreen` parcha ko'rsatkichi; `import.test.ts` | bajarilgan |
| P15-2 | Ish vaqti o'zgarsa AI yangi vaqtni ishlatadi; oldingi qaydlar o'zgarmaydi | `profile_facts.valid_from/valid_to` → `buildAiContext`; `ai.test.ts` "eskirgan ish jadvali…" | bajarilgan |
| P15-3 | AI ishlamasa ham qo'lda amal yaratish va jadvalni tahrirlash | `ActionEditorScreen` → `POST /v1/plans/:id/edit`; `proposal.test.ts` | bajarilgan |
| P15-4 | To'rt soha uchun boshidan oxirigacha bajarish oqimi | `session_screen.dart` 4 ta soha bo'limi | qisman — faqat mashq oqimi avtomatik test bilan qoplangan |
| P15-5 | Kun sig'imidan oshgan reja ko'rinadi, hech biri yo'qolmaydi | `detectConflicts` (`capacity_exceeded`, `time_overlap`) → taklif oynasida | `plan-ops.test.ts` (2 test) | bajarilgan |
| P15-6 | "Yana tavsiya qilma" saqlanadi va bekor qilinadi | `proposal_preferences` + `DELETE /v1/proposal-preferences/:id` | `proposal.test.ts` "rad etish rejani o'zgartirmaydi" | bajarilgan |
| P15-7 | Eskirgan manbaga bog'liq tavsiyalarni topish mumkin | `sources.status` + `GET /v1/sources/:id/affected` | Yo'l mavjud; UI ro'yxati yo'q, avtomatik test yo'q | qisman |

## D. Mobil UX rejasi §12 — dizaynni qabul qilish sinovlari

| ID | Talab | Dalil | Holat |
|---|---|---|---|
| U12-1 | Foydalanuvchi bugungi ishni izohsiz topib boshlay oladi | `today_widget_test.dart` + qurilma: `05-today.png` | bajarilgan |
| U12-2 | Yo'riqnoma/manbaga kirib qaytganda sessiya joyi yo'qolmaydi | Sessiya alohida ekranda + `session_drafts`; `local_db_test.dart`. Qurilmada tekshirilmagan | qisman |
| U12-3 | Yarim mashg'ulotni to'liq bajarilgan deb ko'rsatmasdan saqlash | `savePartial` → `status='partial'`; `stats.test.ts` | bajarilgan |
| U12-4 | Reja va haqiqiy takrorlar farqi tushunarli | `_ExerciseCard` "Rejada" / "Haqiqiy"; qaydni tuzatish `ActionDetailScreen` dan | bajarilgan |
| U12-5 | AI nimani va qaysi davrga o'zgartirayotgani tushunarli | `ProposalScreen` oldin/keyin + doira + kuchga kirish sanasi | bajarilgan |
| U12-6 | Importdagi tushuntirish yo'qolmagani aniqlanadi | `ImportReviewScreen`; qurilma: `04-import-unmapped.png` (paragraf bilim kartasiga tushdi) | bajarilgan |
| U12-7 | Katta shrift va tor ekranda matn kesilmaydi; TalkBack tartibi mantiqli | `today_widget_test.dart` (320 dp × 2.0 shrift, 480 dp); `Semantics` yorliqlari. **TalkBack qurilmada tekshirilmagan** | qisman |
| U12-8 | Internetsiz qayd saqlanadi, qayta ulanishda takrorlanmaydi | `local_db_test.dart`, `sync.test.ts` | bajarilgan |
| U12-9 | Bildirishnoma tegishli amalni ochadi; ruxsat rad etilsa ish to'xtamaydi | `reminders.dart` + `RemindersScreen` ruxsat holati. Qurilmada tekshirildi: `14-notification-opens-action.png`, ruxsat berilmagan holat `15-s6-reminders-scheduled.png` dan oldingi holatda ko'rsatilgan | bajarilgan |
| U12-10 | Bir necha kun tanaffusdan keyin qarz vazifalar devorisiz davom etish | `AdjustTodaySheet` "Tanaffusdan qaytdim" — kelajakka ko'chiradi, qarz yig'ilmaydi | bajarilgan |

## E. Dizayn tadqiqoti (v0.2 qarorlari)

| ID | Talab | Dalil | Holat |
|---|---|---|---|
| D-1 | Dekorativ hafta qatori olib tashlangan; sana sarlavhada | `today_screen.dart::_Header`; `today_widget_test.dart` | bajarilgan |
| D-2 | Mavhum shior o'rniga aniq amal nomi | `_NextActionCard`; test shiorni topmasligini tekshiradi | bajarilgan |
| D-3 | Katta rangli karta neytral yuzaga o'tgan | `StrideCard` → `colors.surface`; urg'u faqat tugma/tanlovda | bajarilgan |
| D-4 | Tartib: vaqt → vazifa → mazmun → tafsilot → boshlash | `_NextActionCard` tartibi | bajarilgan |
| D-5 | Tafsilot tugmalari ≥ 48 dp | `Space.minTarget`; `today_widget_test.dart` "asosiy tugma bosish maydoni" | bajarilgan |
| D-6 | Grafik ustunlari aniq rangda, son bilan | `_WeekBars` (xira rang yo'q, son ustida, Semantics yorlig'i) | bajarilgan |
| D-7 | Rang nomida psixologik va'da yo'q ("Yashil", "Sokin yashil" emas) | `S.paletteGreen = 'Yashil'` | bajarilgan |
| D-8 | Kontrast: matn ≥ 4.5:1, matnsiz ≥ 3:1 | `mobile/test/contrast_test.dart` — 3 palitra × 2 mavzu × 12 juft | bajarilgan |
| D-9 | Yashil qiymatlar hujjatdagi hex bilan aynan | `contrast_test.dart` "yashil palitra hujjatdagi qiymatlarga mos" | bajarilgan |
| D-10 | Indigo/terrakota qiymatlari hujjatda yo'q edi — bu yerda tanlandi va kontrast bilan tekshirildi | `tokens.dart` izohi + `contrast_test.dart` | bajarilgan |
| D-11 | Emulator/qurilmada vizual QA | `docs/screenshots/*.png` — Pixel_7 / Android 16 (API 36) da olingan 10 ta haqiqiy ekran surati; to'liq oqim yurgizildi | qisman — katta shrift, to'q mavzu va TalkBack ekranda sinalmadi |

## F. Tashqi shartga bog'liq

| ID | Talab | Bloker | Nima tayyor |
|---|---|---|---|
| X-1 | Real AI provayderi bilan end-to-end import/chat/sharh | Foydalanuvchida API kalit yo'q | `AnthropicProvider`, `.env.example`, `AI_PROVIDER=anthropic` yo'li, mock bilan o'tgan 11 test |
| X-2 | Haqiqiy MCP mijozi (ChatGPT/Codex) bilan ulanish | Mijoz hisobiga kirish yo'q | To'liq OAuth + MCP serveri; SDK mijozi bilan 9 test o'tgan |
| X-3 | Android qurilmada bildirishnoma, boot tiklash, batareya rejimi | Emulator/qurilmada yurgizilmagan | Kod, kanallar, ruxsat oqimi, jim vaqtlar |
| X-4 | Play Store deklaratsiyalari, privacy policy | Nashr ruxsati so'ralmagan | — |

## G. Ataylab qilinmagan (doira tashqarisida)

| Talab | Sabab |
|---|---|
| Instagram/ekran vaqtini avtomatik o'qish | Mahsulot rejasi §11: "V1da qo'lda qayd kifoya" |
| Android share menyusi va widget | UX rejasi §10: "Keyingi kichik versiya" / "Yadro sinovidan keyin" |
| Dynamic color, tablet/foldable layout | UX rejasi §10: keyingi bosqich |
| Avtomatik namoz taqvimi provayderi | Mahsulot rejasi §6: aniqligi tekshirilgandan keyin |
| Katta retsept/video kutubxonasi, ijtimoiy funksiyalar | Mahsulot rejasi §11 |
