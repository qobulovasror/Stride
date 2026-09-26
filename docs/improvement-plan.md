# Yaxshilash rejasi (audit asosida)

Sana: 2026-09-26 · Manba: to'rt yo'nalishdagi audit (server, mobil, mahsulot, AI) va
mezonlar — OWASP API Top 10 (2023), OWASP ASVS, RFC 9700 + MCP Authorization spec,
OWASP LLM Top 10 (2025), OWASP MASVS v2, WCAG 2.2, BCT Taxonomy v1 (Michie 2013),
Amershi Human-AI guidelines (2019), Gollwitzer & Sheeran (2006), Lally (2010).

Har bo'lim: kod → reviewer agent tekshiruvi → topilgan bug yopiladi → testlar → commit.
Holat belgilari: ⬜ kutmoqda · ✅ bajarildi · ⚠️ qisman (sababi yoziladi).

## P1. Server xavfsizligi: OAuth va autentifikatsiya

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 1.1 | `/oauth/authorize/decision` da `client_id` + `redirect_uri` ro'yxat bilan tekshirilsin (open redirect) | RFC 9700 §4.1, API2 | ✅ |
| 1.2 | Rozilik sahifasiga CSRF tokeni, `frame-ancestors 'none'` / `X-Frame-Options`, redirect host ko'rsatilsin | RFC 9700 §4.4, clickjacking | ✅ |
| 1.3 | `trustProxy` env orqali (standart o'chiq); login/OAuth uchun alohida qattiq limit + hisob bo'yicha lockout | API4, ASVS 2.2.1 | ✅ |
| 1.4 | `TOKEN_PEPPER` productionda majburiy; scrypt N=2^17, parametrlar hashda saqlanadi, eski hash o'qiladi | ASVS 2.4 | ✅ |
| 1.5 | Timezone IANA tekshiruvi (register/profil) | API8, input validation | ✅ |
| 1.6 | CORS ro'yxati env dan; xavfsizlik sarlavhalari; `/health` dan env/model olib tashlansin | API8 | ✅ |
| 1.7 | Mobil tokenga muddat (sirg'aluvchi), parolni o'zgartirish + barcha sessiyalarni bekor qilish | ASVS 3.3 | ✅ (mobil UI: Sozlamalar → Hisob) |
| 1.8 | Ro'yxatdan o'tishda email enumeratsiya/timing farqini kamaytirish | ASVS 2.x | ⚠️ timing tenglashtirildi; ro‘yxatdagi 409 qoldi (email tasdiqlashsiz yashirib bo‘lmaydi) |

## P2. Domen va AI xavfsizligi

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 2.1 | AI muallifli `add_action`/`update` da `whyIsAiGuess` majburan `true` | API3, G11 | ✅ |
| 2.2 | `evidenceClaimIds` foydalanuvchiga tegishliligi tekshirilsin; `settings-routes` join'ga `user_id` | API1/API3 | ✅ |
| 2.3 | Ma'naviy yuklama qoidasini `remove+add` va `set_schedule` orqali aylanib o'tish yopilsin | Domen qoidasi | ✅ |
| 2.4 | `wrapUntrusted` teglarni ekranlasin | LLM01 | ✅ |
| 2.5 | Importdan kelgan faktlar `user_confirmed` emas, `imported` bo'lib, promptda ishonchsiz blokda | LLM01 | ✅ |
| 2.6 | AI xarajat chegarasi: kunlik token budjeti (foydalanuvchi + global), import hajmi chegarasi, SDK timeout/retry | LLM10 | ✅ |
| 2.7 | MCP: RFC 8707 `resource` parametri va audience tekshiruvi; `Origin` tekshiruvi; ichki xato matni tashqariga chiqmasin | MCP spec 2025-06-18 | ✅ |
| 2.8 | MCP tokeni: qisqa access (1 soat) + refresh token rotatsiyasi | OAuth 2.1 §4.3, RFC 9700 | ✅ |
| 2.9 | MCP vositalari ham ma'lumot ulashish ruxsatlariga bo'ysunadi (sog'liq/ma'naviy) | LLM02, GDPR 9 | ✅ |
| 2.10 | `/occurrences/:id/rest` bajarilgan qaydni bosib ketmasin; `PUT /consents` faqat ma'lum doiralar | API3 | ✅ |

## P3. Server operatsion tayyorligi va unumdorlik

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 3.1 | Pool `on('error')`, `statement_timeout`, ulanish timeout | 12-Factor IX | ✅ |
| 3.2 | Migratsiyaga advisory lock | Ko'p nusxada poyga | ✅ |
| 3.3 | `/health/ready` DB tekshiruvi | Readiness | ✅ |
| 3.4 | Yetishmagan indekslar migratsiyasi | Unumdorlik | ✅ |
| 3.5 | `sync/pull` va `/occurrences` oralig'i cheklansin | API4 | ✅ |
| 3.6 | `audit_log` hisob o'chirilganda saqlansin (`set null`) | ASVS 7 | ✅ |
| 3.7 | `proposal-service` dagi rollback bo'ladigan `stale` yozuvi tuzatilsin; o'lik kod | Kod sifati | ✅ |
| 3.8 | Dockerfile, `.dockerignore`, CI (GitHub Actions: typecheck + test + flutter analyze) | 12-Factor, DORA | ✅ |
| 3.9 | Zaxira (backup/restore) yo'riqnomasi `docs/operations.md` | Operatsion | ✅ |

## P4. Mobil xavfsizlik (MASVS)

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 4.1 | Token `flutter_secure_storage` (Keystore) da; eski SharedPreferences dan ko'chirish | MASVS-STORAGE-1 | ✅ |
| 4.2 | `allowBackup=false` + `data_extraction_rules` | MASVS-STORAGE-2 | ⚠️ zaxira yopildi; lokal SQLite shifrlanmagan (SQLCipher native build talab qiladi — keyingi qadam) |
| 4.3 | HTTPS majburiy (faqat lokal/emulator manzillar istisno) + `network_security_config` | MASVS-NETWORK-1 | ✅ |
| 4.4 | 401 → avtomatik chiqish va kirish ekraniga qaytish | MASVS-AUTH | ✅ |
| 4.5 | Release imzosi `key.properties` dan; obfuscation yo'riqnomasi | MASVS-CODE | ✅ |
| 4.6 | Eksport clipboard o'rniga ulashish oynasi / ogohlantirish | MASVS-PRIVACY | ✅ |

## P5. Mobil offline mustahkamligi

| # | Ish | Holat |
|---|---|---|
| 5.1 | Outbox flush uchun mutex; eksponensial backoff (`attempts`) | ✅ |
| 5.2 | `recordCompletion` flush ni kutmasin (offline-first); tugmalarga busy guard | ✅ |
| 5.3 | Izoh `maxLength` (server bilan mos); server bo'sh javob bersa navbat o'chirilmasin | ✅ |
| 5.4 | Chiqishdan oldin flush urinishi | ✅ |
| 5.5 | Sessiya qoralamasi qiyinlik, izoh va uyqu bo'laklarini ham saqlasin | ✅ |

## P6. Sog'liq xavfsizligi va maxfiylik (GDPR 9-modda)

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 6.1 | Promptlarga xavfsizlik qoidalari: og'riq/jarohat, keskin kaloriya kamomadi, ovqatlanish buzilishi signallari → to'xtash va mutaxassisga yo'naltirish | MARS info quality, LLM09 | ✅ |
| 6.2 | Yuklama o'sishi chegarasi (`plan-ops`): AI bir taklifda miqdorni >10% oshira olmaydi | Xavfsiz progressiya | ✅ |
| 6.3 | Ro'yxatdan o'tishda: tibbiy disclaimer, maxsus toifadagi ma'lumot uchun aniq rozilik, 16+ tasdiq; serverda qayd | GDPR 9(2)(a), 8 | ✅ |
| 6.4 | `docs/privacy-policy.md` qoralamasi | GDPR 13 | ✅ qoralama — yuridik ko‘rik kerak |

## P7. Xulq-atvor o'zgarishi (odat hosil qilish)

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 7.1 | Amalga "agar–unda" signal maydoni (`cue`): muharrir, Bugun va eslatmada | Gollwitzer & Sheeran d≈0.65; BCT 1.4 | ✅ |
| 7.2 | Vaqtsiz amallar uchun kunlik eslatma | BCT 7.1 | ✅ |
| 7.3 | Izchillik: "oxirgi 7/28 kundan X", amal bo'yicha (`byAction`) jadval | BCT 2.2, 8.3; Lally | ✅ |
| 7.4 | "Vaqt kam" darhol qisman qayd yozmasin — faqat yengil variantga o'tkazsin | Ma'lumot to'g'riligi | ✅ |
| 7.5 | Qiyinlik shkalasiga izoh (1 = juda oson … 5 = juda qiyin) | BCT 2.3 | ✅ |
| 7.6 | O'tkazib yuborishda sabab (to'siq) tanlovi | BCT 1.2 | ✅ |
| 7.7 | Qiyinlik, izoh va to'siqlar AI kontekstiga (ruxsat doirasida) | Amershi G13 | ✅ |
| 7.8 | Haftalik sharh eslatmasi haqiqatan rejalashtirilsin | BCT 1.5, 7.1 | ✅ |
| 7.9 | Bugun bo'sh holatida "Reja kiritish" harakati | Time-to-first-value | ✅ |

## P8. AI UX

| # | Ish | Mezon | Holat |
|---|---|---|---|
| 8.1 | Taklifda operatsiyalarni alohida tanlab qabul qilish | Amershi G9 | ✅ |
| 8.2 | Rejadagi miqdor diff'i o'qiladigan matnda | G11 | ✅ |
| 8.3 | Amal tafsilotida dalil kuchi (`source_backed`/`planning_decision`/`unverified`) | MARS info quality | ✅ |
| 8.4 | Chat javobiga foydali/foydasiz baho | Amershi G15 | ✅ |

## P9. Namoz vaqtlari

| # | Ish | Holat |
|---|---|---|
| 9.1 | Serverda vaqtlar tartibi tekshiruvi | ✅ |
| 9.2 | Forma orqali kiritish (JSON o'rniga), hisoblash usuli tanlovi, barcha vaqtlar ro'yxatda | ✅ |

## P10. Sifat

| # | Ish | Holat |
|---|---|---|
| 10.1 | Yangi server testlari: OAuth salbiy holatlar, rate limit, timezone, cross-user REST, eksport/o'chirish | ✅ |
| 10.2 | Haftalik ustunlar grafigiga legenda (WCAG 1.4.1); qiyinlik chiplari semantikasi | ✅ |
| 10.3 | Mobil widget testlari: Session, Proposal, Results | ⚠️ Proposal va Results widget testlari; Session oqimi unit testlarda (qoralama, outbox, busy) — to‘liq widget testi SQLite bilan keyingi qadam |
| 10.4 | l10n: qotirilgan matnlarni `S` ga ko'chirish (eng ko'p ishlatiladigan ekranlardan) | ⚠️ Bugun va Sessiya ekranlari ko‘chirildi; qolgan ekranlar bosqichma-bosqich (ARB/gen-l10n keyin) |

## Kiritilmagan (ataylab)

Backlog §C/§D (iOS, widget, dynamic color, Health Connect) — V1 tashqarisi, audit topilmasi emas.
Tashkiliy qarorlar (§E) kod bilan hal qilinmaydi.

---

# 2-bosqich: UI/UX va funksionallik (2026-09-27)

Manba: 1-bosqichdan keyingi UI/UX va funksional tahlil. Uslub o'sha: reja → kod → review → commit.

## P11. Hisobni tiklash

| # | Ish | Holat |
|---|---|---|
| 11.1 | Parolni unutish: bir martalik token (1 soat, HMAC), e-pochta orqali havola; javob e-pochta mavjudligini oshkor qilmaydi | ✅ |
| 11.2 | Mailer adapteri: SMTP (prod) / log (dev, faqat `DEMO_MODE`/test) | ✅ |
| 11.3 | Mobil: "Parolni unutdingizmi?" → kod kiritish → yangi parol | ✅ |

## P12. Vaqt mintaqasi

| # | Ish | Holat |
|---|---|---|
| 12.1 | Qurilmaning IANA mintaqasi ro'yxat/kirishda yuboriladi; o'zgarsa `PATCH /v1/me` | ✅ |

## P13. Bildirishnomalar

| # | Ish | Holat |
|---|---|---|
| 13.1 | Fon handleri: "Keyinga surish" ilova yopiq bo'lsa ham ishlaydi; "Boshlash" ilovani ochadi | ✅ |
| 13.2 | Eslatma sozlamalari tahriri: jim vaqt, necha daqiqa oldin, kanal yoq/o'chir | ✅ |
| 13.3 | Batareya optimizatsiyasi bo'yicha yo'riqnoma (signal kechiksa) | ✅ |

## P14. Reja tahriri

| # | Ish | Holat |
|---|---|---|
| 14.1 | Qo'lda tahrirda doira: faqat bugun / bundan keyin | ✅ |
| 14.2 | Amal muharririda qadamlar va mashq miqdori (yondashuv/takror/og'irlik) | ✅ |

## P15. Natija va AI tashabbusi

| # | Ish | Holat |
|---|---|---|
| 15.1 | O'lchovlar trend grafigi (nuqtalar + chiziq, matnli xulosa) | ✅ |
| 15.2 | Haftalik sharhdan keyin "Rejani moslaymi?" (AI taklif so'rash) — Amershi G3/G4 | ✅ |
| 15.3 | Onboarding / bo'sh holatda namuna rejani sinash (ilova ichidagi namuna JSON) | ✅ |

## P16. Backlog ekranlari

| # | Ish | Holat |
|---|---|---|
| 16.1 | Maqsad ustuvorligi va kunlik vaqt budjeti (B1) | ✅ |
| 16.2 | Manbalar ekrani: holat, tekshirilgan sana, ta'sirlangan amallar (B2) | ✅ |
| 16.3 | O'tgan qaydni tuzatish — ogohlantirishli alohida oqim (B4) | ✅ |
| 16.4 | To'liq tiklash: eksportdan qaydlar, o'lchovlar, uyqu va faktlar (B6) | ✅ |

## P17. Sifat va platforma

| # | Ish | Holat |
|---|---|---|
| 17.1 | l10n: qolgan asosiy ekranlar matnlari `S` ga | ⚠️ Natijalar, haftalik sharh, AI ko‘chirildi (Bugun/Sessiya avval); Reja va Sozlamalar ekranlari qoldi |
| 17.2 | Sessiya ekrani widget testi | ✅ |
| 17.3 | Planshet/keng ekran layout (NavigationRail) | ✅ |
| 17.4 | Dynamic color (Android 12+) ixtiyoriy palitra | ❎ qaror: qilinmadi — WCAG kontrast kafolati (docs/platform-decisions.md) |
| 17.5 | SQLCipher, home widget, share menyu, Health Connect — native qurilish talab qiladi; baholab qaror yoziladi | ❎ qaror hujjatlandi — keyingi versiya (docs/platform-decisions.md) |
