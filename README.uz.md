# Stride

[English](README.md) · **O'zbekcha**

AI bilan tuzgan rejangizni tushunib bajarish, natijani ko'rish va keyingi bosqichni asosli tanlash uchun Android ilovasi.

Yadro sikl: **maqsad → uzoq muddatli reja va bosqichlar → bugungi amal → qanday/nega/manba → haqiqiy natija → tahlil → AI taklifi → foydalanuvchi tasdig'i → yangi reja versiyasi.**

> Holat: **review uchun ichki versiya.** Production-ready emas. Cheklovlar va tekshirilmagan holatlar `docs/review-handoff.md` da.

## Tarkib

| Papka | Nima |
|---|---|
| `server/` | TypeScript backend: REST API, MCP serveri, AI adapteri, domen qoidalari |
| `mobile/` | Flutter ilovasi (Android birinchi), lokal SQLite |
| `docs/` | Arxitektura, talablar matritsasi, review topshirig'i |
| `samples/` | Litsenziyasi aniq namuna import fayllari (CC0-1.0, sun'iy ma'lumot) |

## 1. Talablar

| Vosita | Sinovda ishlatilgan versiya |
|---|---|
| Node.js | 24.14.1 |
| npm | 11.17.0 |
| Docker (PostgreSQL uchun) | 29.6.1 |
| PostgreSQL | 18 (`postgres:18-alpine` konteyneri) |
| Flutter | 3.41.9 (stable) |
| Dart | 3.11.5 |
| JDK | 17 |
| Android SDK | compileSdk 36, minSdk 26 |

## 2. Ma'lumotlar bazasi

Lokal Postgres portni band qilmasligi uchun alohida konteyner ishlatiladi (port **55432**):

```bash
docker run -d --name stride-postgres \
  -e POSTGRES_PASSWORD=stride -e POSTGRES_USER=stride -e POSTGRES_DB=stride \
  -p 55432:5432 postgres:18-alpine

# Testlar uchun alohida baza
docker exec stride-postgres psql -U stride -d postgres -c 'create database stride_test'
```

Sizda allaqachon boshqa Postgres bo'lsa, `server/.env` dagi `DATABASE_URL` ni o'zgartiring.

## 3. Backend

```bash
cd server
cp .env.example .env          # kalitlarsiz namuna; DATABASE_URL ni tekshiring
npm install
npm run migrate               # SQL migratsiyalarni qo'llaydi
npm start                     # http://localhost:8787
```

Tekshirish:

```bash
curl -s localhost:8787/health
# {"ok":true,"ai":{"available":true}}
```

### AI provayderi

Real provayderni yoqish (`.env.example` dagi standart):

```bash
# server/.env
AI_PROVIDER=anthropic
ANTHROPIC_API_KEY=sk-ant-...        # faqat serverda; git ga tushmaydi
AI_MODEL=claude-sonnet-5            # model konfiguratsiyadan olinadi, kodda qotirilmagan
DEMO_MODE=false
```

Kalit bo'lmasa AI yo'llari `503 ai_unavailable` qaytaradi — **ilovaning qolgan qismi
(reja, sessiya, qayd, statistika) odatdagidek ishlaydi.**

Kalitsiz sinab ko'rish uchun demo rejimi:

```bash
AI_PROVIDER=mock
DEMO_MODE=true
```

`mock` — tarmoqqa chiqmaydigan, qoidaga asoslangan o'rinbosar. **U faqat `DEMO_MODE=true`
yoki `NODE_ENV=test` bilan ishlaydi**, va uning javoblari AI sifatining dalili emas.

Holatni ko'rish: `curl -s localhost:8787/health` yoki ilovada AI → holat qatori.

### Deploy: xavfsizlik sozlamalari

| O'zgaruvchi | Nima uchun |
|---|---|
| `NODE_ENV=production` | `TOKEN_PEPPER` berilmasa server ishga tushmaydi |
| `TOKEN_PEPPER` | Tokenlar HMAC kaliti; uzun tasodifiy qiymat |
| `TRUST_PROXY` | Teskari proksi (nginx, LB) ortida `true` yoki proksi IP/CIDR ro'yxati. Bo'sh qolsa barcha mijozlar proksi IP sini bo'lishadi va kirish limiti umumiy bo'lib qoladi |
| `CORS_ORIGINS` | Faqat brauzer mijozi bo'lsa; mobil ilova uchun bo'sh |
| `AUTH_RATE_LIMIT` | Kirish/ro'yxat/OAuth yo'llari uchun IP bo'yicha daqiqalik chegara (standart 10) |
| `PUBLIC_URL` | `https://...` bo'lsa HSTS sarlavhasi qo'shiladi |
| `SMTP_URL`, `MAIL_FROM` | Parolni tiklash kodi uchun (masalan `smtps://user:pass@smtp.example.uz:465`) |

Hisob 10 ta ketma-ket xato paroldan keyin 15 daqiqaga qulflanadi. Mobil sessiya 60 kun
ishlatilmasa tugaydi; parol almashtirilsa boshqa barcha sessiyalar va AI ulanishlari yopiladi.

Provayder almashtiriladigan: `server/src/ai/provider.ts` interfeysini bajaruvchi yangi klass qo'shib,
`server/src/ai/index.ts` da ro'yxatga oling.

### Namuna ma'lumot

```bash
cd server && DEMO_MODE=true npm run seed:demo
# demo@stride.local / demo-parol-12345 — 5 amalli namuna reja
```

Namuna faqat `DEMO_MODE=true` bilan yaratiladi va alohida hisobda turadi, shuning uchun
haqiqiy qaydlaringiz bilan aralashmaydi.
Kirgandan keyin ilova maxfiylik siyosatiga rozilik so'raydi (namuna hisob uchun ham rozilik
oldindan belgilanmaydi — GDPR 9-modda). Rozilik bo'lmasa server qayd yozishni rad etadi.

## 4. Mobil ilova

```bash
cd mobile
flutter pub get
flutter run                                   # ulangan qurilma yoki emulatorda
# yoki server manzilini kompilyatsiya vaqtida berish:
flutter run --dart-define=STRIDE_API=http://192.168.1.10:8787
```

Server manzili ilova ichida ham o'zgartiriladi: **Bugun → profil belgisi → Server manzili**.

- Android emulatori uchun: `http://10.0.2.2:8787`
- Haqiqiy telefon uchun: kompyuteringizning LAN IP manzili, masalan `http://192.168.1.10:8787`

### Android build

```bash
cd mobile
flutter build apk --debug      # build/app/outputs/flutter-apk/app-debug.apk

# Release: faqat https server, kod obfuskatsiyasi, imzo kaliti android/key.properties da
flutter build apk --release \
  --dart-define=STRIDE_API=https://stride.example.uz \
  --obfuscate --split-debug-info=build/symbols
```

`android/key.properties` (git ga tushmaydi):

```properties
storeFile=/abs/path/stride-release.jks
storePassword=...
keyAlias=stride
keyPassword=...
```

Fayl bo'lmasa release build imzolanmaydi (debug kalit bilan tasodifan imzolanmasin).

Xavfsizlik: sessiya tokeni Android Keystore bilan shifrlangan xotirada (`flutter_secure_storage`);
ilova ma'lumoti Google zaxirasiga tushmaydi (`allowBackup=false`); release build'da server manzili
faqat `https`. Debug build'da emulator va lokal tarmoq uchun `http` ham ishlaydi.

## 5. Testlar

```bash
# Server: unit + integratsiya (Postgres kerak)
cd server
npm run typecheck
npm test                       # 226 test
npm run test:unit              # faqat domen qoidalari
npm run test:integration       # DB/API/sync/MCP

# Mobil
cd ../mobile
flutter analyze
flutter test                   # 92 test (xavfsizlik, offline, kontrast, UI oqimlari)
```

Testlar `stride_test` bazasidan foydalanadi va har yurishda uni tozalaydi.

## 6. Tashqi AI yordamchisini ulash (MCP)

Server haqiqiy MCP protokolini (Streamable HTTP) `POST /mcp` da beradi. Ulanish OAuth 2.1 + PKCE orqali:

1. Mijoz `GET /.well-known/oauth-protected-resource` va `/.well-known/oauth-authorization-server` ni o'qiydi.
2. `POST /oauth/register` — dinamik mijoz ro'yxati.
3. `GET /oauth/authorize` — brauzerda rozilik sahifasi (kirish + ruxsatlar).
4. `POST /oauth/token` — `code_verifier` bilan token. Access token 1 soat, refresh token 90 kun;
   `grant_type=refresh_token` har safar yangi juftlik beradi, eski refresh token qayta kelsa ulanish yopiladi.
   Ixtiyoriy `resource` (RFC 8707) faqat `<PUBLIC_URL>/mcp` bo'lishi mumkin.
5. `POST /mcp` — `Authorization: Bearer <token>`. Brauzerdan kelgan so'rovning `Origin` i
   `PUBLIC_URL` yoki `CORS_ORIGINS` da bo'lishi shart.

MCP vositalari ham **Sozlamalar → Ma'lumot ulashish** ruxsatlariga bo'ysunadi: sog'liq (mashq, uyqu,
ovqat) va ma'naviy sohalar yoqilmaguncha tashqi AI ularni ko'rmaydi (`withheld` maydoni buni bildiradi).

Vositalar: `get_plan`, `get_progress_summary`, `get_action_sources`, `propose_plan_import`, `propose_plan_patch`.

Ulanishni bekor qilish: ilovada **Sozlamalar → AI yordamchisini ulash → Ulanishni bekor qilish**.

## 7. Namuna ma'lumot

`samples/namuna-reja.json` va `samples/namuna-reja.md` — CC0-1.0, sun'iy ma'lumot, maxfiy hech narsa yo'q.
Ilovada: **Reja → Reja kiritish** → faylni joylashtiring → tekshiring → faollashtiring.

## 8. Maxfiylik

- AI provayder kalitlari faqat serverda; `.env.example` da namuna qiymatlar.
- AIga faqat foydalanuvchi ruxsat bergan faktlar yuboriladi (`Sozlamalar → Ma'lumot ulashish`).
- Eksport (`/v1/me/export`) shaxsiy ma'lumotni o'z ichiga oladi va buni ochiq ko'rsatadi.
- Diagnostika loglarida so'rov tanasi va maxfiy maydonlar yozilmaydi.

## Litsenziya

[MIT](LICENSE). `samples/` ichidagi namunalar CC0.
