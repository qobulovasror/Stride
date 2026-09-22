# Review topshirig'i

Sana: 2026-09-21 · Branch: `main` · Holat: **review uchun ichki versiya, production-ready emas**

> **Ikki tur review o'tdi.**
>
> - 1-tur (`stride-code-review.md`, HEAD `403d44e`) — 12 topilma (R1–R12). Hammasi tuzatildi.
> - 2-tur (`stride-code-review-round2.md`, HEAD `99cc438`) — 7 topilma (S1–S7). Hammasi tuzatildi.
>
> 2-turda eng muhimi **S1**: 1-turda men ruxsat qo'llanishini to'g'rilab, standart qiymatni
> `health_records=true` ga o'zgartirgan va testni shunga moslashtirgan edim. Bu talabdan
> chekinish edi — standart `false` ga qaytarildi va testlar to'g'ri talabga tiklandi.
>
> Har topilma uchun avval bugni ko'rsatadigan regression test yozildi.
> Tafsilot: **`docs/review-fixes.md`**. Tuzatish davomida reviewlarda yo'q ikkita
> qo'shimcha xato ham topildi (qisman tahrir maydonlarni tozalab ketishi; ruxsat
> "so'ralmagan"ni "rad etilgan" deb ko'rsatishi) — ular ham tuzatildi.
>
> Testlar: server **139** (74 → 122 → 135 → 139), mobil **53** (31 → 44 → 48 → 53).
> Oxirgi yurish: 2026-09-22, 139/139 va 53/53 o'tdi. Uchinchi review topilmalari
> (T1–T3) tuzatildi; o'sha kuni kalendarga bog'liq 4 ta test ham sanadan mustaqil
> qilindi (`docs/review-fixes.md`).
> Migratsiyalar: `002`–`005`. Mobil SQLite schema v2.

---

## 1. Nima qurildi

Uchta hujjat (`mahsulot-rejasi.md`, `mobile-ux-rejasi.md`, `design-research.md`) asosida ishlaydigan
Android ilovasi + TypeScript backend + MCP serveri. Yadro sikl to'liq ishlaydi:

**reja importi → bugungi amal → qanday/nega/manba → bajarish va haqiqiy natija → statistika → AI taklifi → tasdiq → yangi reja versiyasi.**

Uchala AI kirish yo'li V1 da mavjud:

| Yo'l | Holat |
|---|---|
| Matn / Markdown / JSON importi | Ishlaydi (emulatorda oxirigacha yurgizildi) |
| Ilova ichidagi AI chat | Ishlaydi; provayder adapteri orqali. Real kalit yo'q — mock bilan tekshirilgan |
| MCP orqali tashqi AI | Ishlaydi; haqiqiy protokol mijozi bilan 9 ta test o'tgan |

## 2. Muhim fayllar (reviewni shu tartibda boshlang)

| # | Fayl | Nega muhim |
|---|---|---|
| 1 | `server/src/domain/proposal-service.ts` | **Yagona yozish yo'li.** Barcha reja o'zgarishi shu yerdan o'tadi: eskirgan versiya, atomarlik, rollback |
| 2 | `server/src/domain/plan-ops.ts` | Operatsiya semantikasi, qulflangan amal, ma'naviy soha chegarasi, to'qnashuv aniqlash |
| 3 | `server/src/domain/stats.ts` | Deterministik statistika; "ikki marta sanamaslik" qoidasi `bucketOf` da |
| 4 | `server/src/db/plan-repo.ts` | Versiya yaratish va sessiyalarni qayta generatsiya (tarixga tegmaslik) |
| 5 | `server/src/mcp/server.ts` | MCP vositalari, scope tekshiruvi, foydalanuvchini tokendan olish |
| 6 | `server/src/api/oauth-routes.ts` | OAuth 2.1 + PKCE, rozilik sahifasi |
| 7 | `server/src/ai/import-service.ts` + `server/src/domain/segments.ts` | Import quvuri; ajratilmagan parcha DETERMINISTIK hisoblanadi |
| 8 | `server/migrations/001_core.sql` | To'liq sxema, izohlar bilan |
| 9 | `mobile/lib/data/repository.ts`… `repository.dart` | Offline-first: kesh, outbox, idempotent yuborish |
| 10 | `mobile/lib/ui/today/session_screen.dart` | Soha bo'yicha bajarish oqimlari, qoralama saqlash |
| 11 | `mobile/lib/theme/tokens.dart` + `mobile/test/contrast_test.dart` | Dizayn tokenlari va WCAG tekshiruvi |

## 3. Toza muhitdan ishga tushirish

`README.md` da to'liq. Qisqacha:

```bash
docker run -d --name stride-postgres -e POSTGRES_PASSWORD=stride -e POSTGRES_USER=stride \
  -e POSTGRES_DB=stride -p 55432:5432 postgres:18-alpine
docker exec stride-postgres psql -U stride -d postgres -c 'create database stride_test'

cd server && cp .env.example .env && npm install && npm run migrate && npm start

cd ../mobile && flutter pub get && flutter run   # emulator uchun API: http://10.0.2.2:8787
```

## 4. Namoyish ssenariysi (10 daqiqa)

1. **Hisob yaratish** — Welcome ekranida "Hisob yaratish", e-pochta + 8+ belgili parol.
2. **Import** — Reja → Reja kiritish → Markdown → `samples/namuna-reja.md` matnini joylashtiring → Tekshirish.
   - Ajratilgan amallar, ularning **asl matndagi parchasi**, cheklovlar va **bilim kartasi** ko'rinadi.
   - Vazifaga aylanmagan paragraf "Bilimlar" ga tushadi — yo'qolmaydi.
3. **Faollashtirish** → Bugun ekranida navbatdagi amal chiqadi.
4. **Qanday · Nega · Manba** — Manba bo'limida import qilingan asl matn parchasi ko'rinadi.
5. **Boshlash** → qiyinlik, izoh → **Yakunlash** yoki **Qisman saqlash**.
6. **Natijalar** — holatlar (bajarildi / qisman / qaydsiz / dam), qayd qamrovi, haftalik ustunlar.
7. **MCP** — `server/test/tools/mcp-smoke.ts` (quyida) haqiqiy protokol mijozi bilan ulanadi.
8. **Sozlamalar** — AI yordamchisini ulash, ma'lumot ulashish, eslatmalar, eksport, hisobni o'chirish.

JSON importi uchun `samples/namuna-reja.json` (5 amal, 2 bilim kartasi, namoz uchun `date_bound` amal).

## 4b. MCP ni qo'lda tekshirish

Server ishlab turganda, hisobi bor foydalanuvchi bilan:

```bash
cd server && npm run mcp:smoke -- <email> <parol>
```

Haqiqiy yurgizilgan natija (2026-09-21):

```
client_id: cli_hLasmJBgUX6nYYk-
scope: plan:read progress:read sources:read proposal:write
vositalar: get_plan, get_progress_summary, get_action_sources, propose_plan_import, propose_plan_patch
get_plan: "Kuch ortishi va barqaror uyqu tartibi", 5 ta amal, serverDataAsOf=2026-09-21T02:55:27.945Z
get_progress_summary: {"planned":3,"done":0,"partial":0,"skipped":0,"moved":0,"rest":0,"no_record":0}
OK — MCP protokoli, OAuth va vositalar ishladi.
```

## 5. Test buyruqlari va natijalari

```bash
cd server && npm run typecheck && npm test
# tsc --noEmit: xatosiz
# vitest: 139 passed (6 unit fayl, 16 integratsiya fayl)

cd ../mobile && flutter analyze && flutter test
# analyze: No issues found
# test: 48 passed (contrast 14, local_db 8, today_widget 11, reminder_plan 12, reminder_sync 3)
```

Eng muhim testlar qayerda:

| Talab | Test |
|---|---|
| Import yo'qotishi/dublikati | `server/test/integration/import.test.ts` |
| Stale proposal + bir vaqtda ikki tasdiq | `server/test/integration/proposal.test.ts` |
| Rollbackdan keyin tarix | `server/test/integration/proposal.test.ts` |
| Offline qayta yuborish, to'qnashuv, izolyatsiya | `server/test/integration/sync.test.ts` |
| MCP protokol + OAuth + scope + bekor qilish | `server/test/integration/mcp.test.ts` |
| AI xatosi, sxema buzilishi, statistikani AI o'zgartira olmasligi | `server/test/integration/ai.test.ts` |
| Import ichidagi buyruq ruxsatga tegmasligi | `server/test/integration/import.test.ts` |
| Ulashish doiralari (profil / sog'liq / ma'naviy) | `server/test/integration/ai.test.ts`, `ai-consent.test.ts` |
| **R1** MCP tokeni /v1 yuzasiga kira olmasligi | `server/test/integration/security.test.ts` |
| **R3** Taklif doirasi semantikasi | `server/test/integration/proposal-scope.test.ts` |
| **R4/R5** Import bosqichi va qoralama bosqich | `server/test/unit/import-phase.test.ts`, `unit/schedule.test.ts` |
| **R6** Aylanuvchi ufq | `server/test/integration/horizon.test.ts` |
| **R7** Kelib chiqish versiyalar orasida | `server/test/integration/provenance.test.ts` |
| **R8** Eskirgan sessiya offline navbatni to'smasligi | `server/test/integration/offline-stale.test.ts` |
| **R10** AI kvotasi chaqiruvdan oldin | `server/test/integration/ai-quota.test.ts` |
| **R11/R12** Import qayta urinishi va tuzatish | `server/test/integration/import-retry-edit.test.ts` |
| **R9** Eslatmalar rejasi | `mobile/test/reminder_plan_test.dart` |
| **S1/S2/S3** Ruxsat chegaralari (standart, eski tarix, bosqich nomlari) | `server/test/integration/consent-boundary.test.ts` |
| **S4** Ko'chirilgan sessiya ufqni bloklamasligi | `server/test/integration/horizon.test.ts` |
| **S5** Bir kunlik tuzatish takliflarni eskirtirmasligi | `server/test/integration/proposal-scope.test.ts` |
| **S6** Eslatma oynasining serverdan yuklanishi | `mobile/test/reminder_sync_test.dart` |
| **S7** Rad etilgan qaydlarning saqlanishi | `mobile/test/local_db_test.dart` |
| Restartdan keyin sessiya | `mobile/test/local_db_test.dart` |
| Kontrast (3 palitra × 2 mavzu) | `mobile/test/contrast_test.dart` |
| Katta shrift, tor/keng ekran, offline banner | `mobile/test/today_widget_test.dart` |

## 6. Qurilmada tekshirilgan (emulator: Pixel_7, Android 16, API 36)

`docs/screenshots/` da Pixel_7 emulatorida olingan 17 ta haqiqiy ekran surati (tavsiflar `docs/screenshots/README.md` da):

| Fayl | Nima ko'rsatadi |
|---|---|
| `01-welcome.png` | Birinchi ochish: qiymat + namunaviy kun |
| `03-import-review.png` | Import tekshiruvi: ajratilgan amallar, "Matndan olindi" belgisi, asl parcha |
| `04-import-unmapped.png` | Cheklovlar + bilim kartasi (vazifa bo'lmagan paragraf saqlangan) |
| `05-today.png` | Bugun: vaqt → vazifa → Qanday/Nega/Manba → Boshlash |
| `06-action-detail.png`, `07-source.png` | Uch qatlam; Manba ichida import qilingan asl matn |
| `08-session.png` | Bajarish: qiyinlik, izoh, Yakunlash / Qisman saqlash / O'tkazildi |
| `09-today-after.png` | Qayddan keyin "Bugun bajarilgan" guruhi |
| `10-results.png` | Statistika: qamrov, holatlar, haftalik ustunlar |

**Qurilmada tasdiqlangan:** import → reja → sessiya → qayd → statistika oqimi, ilovani qayta ochganda
rejaning saqlanishi, edge-to-edge joylashuv, o'zbekcha matnlarning sig'ishi, Predictive Back.

### Qurilmada topilgan va tuzatilgan xato (birinchi yurish)

**Natijalar ekrani qayddan keyin avtomatik yangilanmasdi.** `IndexedStack` ichida ekran tirik
qolgani uchun `statsProvider` eski qiymatni ko'rsatardi. Root-cause qurilmada tasdiqlandi:

- UI "3 Rejalangan" ko'rsatdi (`10-results.png` dan oldingi holat),
- bazada esa holat to'g'ri edi (`select status … from scheduled_occurrences` → `done`),
- pastga tortib yangilagandan keyin UI to'g'ri sonlarni ko'rsatdi: "1 Bajarildi, 2 Rejalangan,
  qamrov 100% (1/1)" (`10-results.png`).

Tuzatildi: qayd, taklif qabuli, import faollashtirilishi, to'qnashuv hal qilinishi va
"Bugunni moslash"dan keyin `ref.invalidate(statsProvider)` chaqiriladi (`mobile/lib/ui/**`, 5 joy).

**Tuzatish qurilmada tasdiqlandi** (ikkinchi yurish): Natijalar → Bugun → sessiyani yakunlash →
Natijalar — sonlar pastga tortmasdan yangilandi (`docs/screenshots/11-results-after-fix.png`).

### Eslatmalar uchun S6 qabul testi (uchinchi yurish, 2026-09-22)

Bo'sh lokal baza (`pm clear`) + serverda **faqat ertangi** amal (`00:20`, lead 10 daqiqa):
Bugun ekrani bo'sh qoladi (`16-s6-today-empty.png`), lekin ertangi sessiya server'dan yuklanib
signal yoziladi — `dumpsys alarm`: `RTC_WAKEUP origWhen=2026-09-22 00:10:00.000 ...
uz.stride.app/...ScheduledNotificationReceiver`, UI da "Rejalashtirilgan signallar: 1"
(`15-s6-reminders-scheduled.png`). Ilova HOME bilan fonga qo'yilgach (force-stop ishlatilmadi)
bildirishnoma 00:11 da keldi (`17-s6-reminder-fired.png`). Batafsil: `docs/review-fixes.md` § S6.

## 7. Tekshirilmagan holatlar

| Holat | Sabab |
|---|---|
| **Real AI provayderi bilan end-to-end** | API kalit yo'q. Adapter, sozlash yo'li va testlar tayyor; `AI_PROVIDER=anthropic` + `ANTHROPIC_API_KEY` + `AI_MODEL` kiritilsa ishlaydi. Mock bilan o'tgan testlar AI sifati dalili EMAS |
| **Snooze tugmasi, boot tiklash, batareya rejimi** | Kod bor; qurilmada bosib sinalmadi. Signal yonishi va bosilganda ochilishi esa tasdiqlangan |
| **Ikki haqiqiy qurilma bilan offline to'qnashuv** | Ssenariy server darajasida ikki mijoz sifatida takrorlandi (`offline-stale.test.ts`) |
| **Haqiqiy MCP mijozi (ChatGPT/Codex)** | Mijoz hisobiga kirish yo'q. SDK mijozi bilan to'liq oqim tekshirilgan |
| **Bildirishnomalar** | Qurilmada tekshirildi: ruxsat oqimi, jadval, ertangi sessiya uchun signal va bosilganda amalning ochilishi (`12`–`17` suratlar). Snooze tugmasining o'zi hali bosilmadi |
| **Qayta ishga tushirishdan keyin eslatmalar** | BOOT_COMPLETED receiver manifestda; sinalmagan |
| **TalkBack tartibi** | `Semantics` yorliqlari qo'yilgan; skrinreader bilan yurilmagan |
| **Haqiqiy telefon** | Faqat emulator (Pixel_7, API 36) |
| **statsProvider invalidatsiyasi tuzatilgandan keyingi qurilma sinovi** | Emulator ANR bo'ldi; yuqoriga qarang |
| **To'q mavzu va katta shriftda qurilma sinovi** | Widget testlarida qoplangan, ekranda emas |
| **Release APK va imzo** | Faqat `--debug`. Release uchun signing config kerak |
| **Eksport/o'chirish oqimi UI da** | Server yo'llari bor, UI bor; avtomatik test yo'q |
| **Ovqat/uyqu/ma'naviy sessiya oqimlari** | Kod bor va kompilyatsiya qilinadi; avtomatik test faqat mashq oqimida |

## 8. Ochiq risklar va cheklovlar

1. **Mock ajratgich sifati past.** `AI_PROVIDER=mock` bo'lganda import qoidaga asoslangan
   parser bilan bajariladi va amal nomlariga ortiqcha so'zlar (hafta kunlari, davomiylik) qo'shilib qoladi
   — ekran suratlarida ko'rinadi. Real provayder bilan bu boshqacha bo'ladi; mock faqat
   quvurning ishlashini ko'rsatadi.
2. **Restore oqimi to'liq emas.** Eksport JSON butun ma'lumotni beradi, lekin import faqat
   reja qismini qayta yaratadi; bajarish qaydlarini qaytarish yo'li yo'q.
3. **Bir foydalanuvchida bir nechta faol reja** qo'llab-quvvatlanadi, lekin Natijalar ekrani
   hozircha birinchi rejani ko'rsatadi — reja tanlash UI si yo'q.
4. **Bilim kartalari qidiruvi** `ilike` bilan; katta hajmda indeks kerak bo'ladi.
5. **`regenerateOccurrences` gorizonti 28 kun.** Undan uzoq kelajakdagi sessiyalar reja
   ochilganda emas, keyingi qayta generatsiyada paydo bo'ladi.
6. **Rate limit umumiy** (300 so'rov/daqiqa), foydalanuvchi bo'yicha emas.
7. **NDK versiyasi qotirilgan** (`27.1.12297006`), chunki standart qiymat 2.4 GB yuklab olishni
   talab qildi va bu muhitda tugamadi. Loyihada native kod yo'q; boshqa muhitda bu qatorni olib tashlash mumkin.
8. **`path_provider` olib tashlandi** — uning Android implementatsiyasi `jni` paketini tortadi va
   u NDK/CMake bilan qurilmadi. Ishlatilmayotgan edi.

## 9. Keyingi qadam (tavsiya etilgan tartib)

1. `ANTHROPIC_API_KEY` qo'shib, import/chat/sharhni real provayder bilan yurgizish; prompt sifatini baholash.
2. Haqiqiy telefonda bildirishnomalar, jim vaqtlar, qayta ishga tushirish va batareya rejimi sinovi.
3. TalkBack bilan Bugun → Bajarish → Natijalar oqimini o'tish.
4. Natijalarda reja tanlash va davr tanlash UI si.
5. Restore oqimini to'ldirish (qaydlarni ham qaytarish).
6. Release signing config va `flutter build apk --release`.
7. Ovqat/uyqu/ma'naviy oqimlar uchun widget testlari.

## 10. Build artefakti

```
mobile/build/app/outputs/flutter-apk/app-debug.apk
```

`adb install -r mobile/build/app/outputs/flutter-apk/app-debug.apk`

## 11. Commitlar

```bash
git log --oneline
```

Har bosqich alohida commitda: domen + server skeleti, testlar, mobil ilova, hujjatlar.

## 12. Reviewdan keyingi qurilma sinovi (ikkinchi yurish)

| Nima | Natija |
|---|---|
| Import qilingan reja → Bugun → sessiya (yondashuvlar bilan) → yakunlash | ✅ |
| Qayddan keyin Natijalar avtomatik yangilanishi | ✅ `11-results-after-fix.png` |
| Eslatma ruxsati dialogi va holatning yangilanishi | ✅ `12-reminders.png` |
| Signalning haqiqatan yonishi (kanal, ikki amal tugmasi) | ✅ `13-notification.png` |
| Bildirishnoma bosilganda aynan o'sha amalning ochilishi | ✅ `14-notification-opens-action.png` |
| Snooze, boot tiklash, batareya rejimi | ❌ sinalmadi |

## 12b. Ikkinchi review (S1–S7) — qisqacha

| Topilma | Nima edi | Nima qilindi |
|---|---|---|
| S1 | Sog'liq ruxsati standart yoqiq edi (men o'zgartirgan edim) | Standart `false` ga qaytarildi; cheklov AI ekranida tushuntiriladi va u yerdan yoqiladi |
| S2 | `'{}' <@ X` doim rost — migratsiyagacha yozilgan chat tarixi qaytardi | Migratsiya `004` + `none`/`legacy_unknown` belgilari + `cardinality > 0` himoyasi |
| S3 | Yashirilgan sohaning bosqich nomlari va rad etish kalitlari promptga kirardi | Filtr bosqichlarga va `pattern_key` larga ham qo'llanadi |
| S4 | Bitta sessiyani uzoqqa ko'chirish ufq generatsiyasini to'xtatardi | `plans.generated_through` + bo'shliqlarni ta'mirlash |
| S5 | Bir kunlik chetlanish boshqa takliflarni eskirtirardi | Faqat versiya o'zgarganda va faqat bazasi mos kelmaydiganlar eskiradi |
| S6 | Eslatma rejasi uchun 7 kunlik sessiyalar yuklanmasdi | `buildReminderSyncPlan` intervalni serverdan yuklaydi va keshlaydi |
| S7 | Rad etilgan qaydlarning mazmuni yo'qolardi | Lokal `failed_records` + Bugun ekranida tuzatish oqimi |

## 13. V1 dan tashqarida qolgan takliflar

`docs/backlog.md` — mahsulot rejasi §15 dagi qaysi taklif V1ga kirgani va qaysi biri
backlogda qolgani, sababi bilan. Yangi bandlar avtomatik majburiyatga aylantirilmadi.
