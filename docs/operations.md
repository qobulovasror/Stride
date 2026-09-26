# Stride — operatsion yo'riqnoma

Sana: 2026-09-26. Bu hujjat serverni ishlab chiqarishda yuritish uchun: ishga tushirish,
tekshiruv, zaxira va tiklash. Xavfsizlik o'zgaruvchilari `README.md` → "Deploy" bo'limida.

## 1. Ishga tushirish

```bash
cd server
docker build -t stride-server .
docker run -d --name stride --env-file .env -p 8787:8787 stride-server
```

- Migratsiyalar ishga tushishda avtomatik qo'llanadi. Bir nechta nusxa bir vaqtda
  ko'tarilsa ham `pg_advisory_lock` ularni navbat bilan, bir marta bajaradi.
- `NODE_ENV=production` da `TOKEN_PEPPER` bo'lmasa server ishga tushmaydi.
- Teskari proksi ortida `TRUST_PROXY` ni sozlang, aks holda kirish limiti umumiy bo'ladi
  (serverning ishga tushish logida ogohlantirish chiqadi).

## 2. Tekshiruvlar

| Yo'l | Maqsad | Javob |
|---|---|---|
| `GET /health` | Liveness: jarayon tirik | `{"ok":true,"ai":{"available":…}}` |
| `GET /health/ready` | Readiness: DB ga ulanish bor | `200 {"ok":true,"db":true}` yoki `503` |

Docker `HEALTHCHECK` liveness uchun `/health` ni ishlatadi (DB qisqa uzilsa konteyner qayta
ishga tushmaydi). Load balancer trafik yuborishdan oldin `/health/ready` ni tekshirsin.

## 3. Cheklovlar (standart qiymatlar)

| Nima | Qiymat | Qayerda |
|---|---|---|
| DB so'rov vaqti | 15 s (`statement_timeout`) | `src/db/pool.ts` |
| DB ulanish kutish | 5 s | `src/db/pool.ts` |
| Umumiy so'rov limiti | 300/daqiqa (IP) | `src/app.ts` |
| Kirish/OAuth limiti | `AUTH_RATE_LIMIT`/daqiqa (IP) + 10 xato → 15 daq qulf (hisob) | `src/lib/login-guard.ts` |
| AI | `AI_DAILY_REQUEST_LIMIT`, `AI_DAILY_TOKEN_LIMIT`, `AI_GLOBAL_DAILY_TOKEN_LIMIT` | `src/ai/quota.ts` |
| Sessiyalar oralig'i | 400 kun | `GET /v1/occurrences` |
| Sinxron tortish | bir javobda 5000 qator; kesilsa `truncated` + `nextSince` | `GET /v1/sync/pull` |

## 4. Zaxira (backup)

Ma'lumotning yagona haqiqat manbai — PostgreSQL. Sog'liq va diniy ma'lumot (GDPR 9-modda)
bo'lgani uchun zaxira **shifrlangan** holda saqlanadi.

Kunlik to'liq nusxa (cron, 03:00):

```bash
pg_dump --format=custom --no-owner "$DATABASE_URL" \
  | gpg --symmetric --cipher-algo AES256 --batch --passphrase-file /etc/stride/backup.key \
  > /backups/stride-$(date +%F).dump.gpg
find /backups -name 'stride-*.dump.gpg' -mtime +30 -delete
```

- Saqlash muddati: 30 kun. Hisob o'chirilsa, zaxiralarda u ko'pi bilan 30 kun qoladi —
  bu maxfiylik siyosatida aytiladi (`docs/privacy-policy.md`).
- Nusxalar serverdan tashqarida (boshqa hudud/provayder) saqlanadi.
- Imkon bo'lsa, boshqariladigan Postgres'ning PITR (WAL arxivi) imkoniyatini yoqing:
  RPO bir necha daqiqaga tushadi.

## 5. Tiklash (restore)

Oyiga bir marta **sinov tiklash** bajariladi — tekshirilmagan zaxira zaxira emas.

```bash
gpg --decrypt --batch --passphrase-file /etc/stride/backup.key /backups/stride-2026-09-26.dump.gpg > /tmp/stride.dump
createdb stride_restore
pg_restore --no-owner --dbname=stride_restore /tmp/stride.dump
psql stride_restore -c 'select count(*) from users; select max(name) from schema_migrations;'
shred -u /tmp/stride.dump
```

Ishlab chiqarishni tiklash: serverni to'xtating → bazani `pg_restore --clean` bilan tiklang →
serverni ishga tushiring (yetishmagan migratsiyalar avtomatik qo'llanadi) → `/health/ready`.

## 6. Loglar va kuzatuv

- Fastify JSON loglari stdout ga yoziladi; so'rov tanasi va maxfiy maydonlar yozilmaydi.
- Audit izi `audit_log` jadvalida; hisob o'chirilganda ham saqlanadi (`user_id` bo'shatiladi).
- Kuzatish kerak bo'lgan belgilar: `/health/ready` 503, `account_locked` ko'payishi,
  `connection.refresh_reuse` audit yozuvi (o'g'irlangan MCP token belgisi), AI budjet tugashi (409).

## 7. CI

`.github/workflows/ci.yml`: server (typecheck + Postgres bilan testlar) va mobil
(`flutter analyze` + `flutter test`) har push va PR da.
