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
