# Stride — qurish rejasi va arxitektura qarorlari

Sana: 2026-09-21 · Manba hujjatlar: `mahsulot-rejasi.md` (v0.2), `mobile-ux-rejasi.md` (v0.2), `design-research.md` (v0.2)

## 1. Stack qarori

| Qatlam | Tanlov | Sabab |
|---|---|---|
| Mobil | Flutter 3.41.9 / Dart 3.11.5, Android birinchi | Hujjat §9 dastlabki tavsiyasi; muhitda o'rnatilgan |
| Telefon bazasi | SQLite (`sqflite`) | Offline-first o'qish/yozish, hujjat talabi |
| Backend | TypeScript + Node 24 + Fastify 5 | Modulli monolit; mikroservis qurilmaydi |
| Server bazasi | PostgreSQL 18 (lokal `postgres` xizmati ishlayapti) | Hujjat §9 |
| Migratsiya | Oddiy SQL fayllar + kichik runner | ORM abstraksiyasi keraksiz; SQL ko'rinadi va reviewга qulay |
| Validatsiya | zod (server), bir joyda — `server/src/domain` | Uchala kirish yo'li bitta validator ishlatadi |
| MCP | `@modelcontextprotocol/sdk`, Streamable HTTP transport | Haqiqiy protokol serveri, REST nomlash emas |
| AI | Adapter interfeysi + Anthropic provayderi + mock | Provayder almashtiriladigan; model `.env` dan |
| Holat (Flutter) | `flutter_riverpod` | Oddiy, test qilinadigan |

### Nega Anthropic asosiy provayder
Bitta real provayder integratsiyasi talab qilingan. Anthropic Messages API tanlandi: tool-use orqali qat'iy JSON sxema olish mumkin, uzun o'zbekcha matn importi uchun katta kontekst oynasi bor. Model nomi kodda qotirilmagan — `AI_MODEL` env o'zgaruvchisidan olinadi. `AiProvider` interfeysi ortida OpenAI yoki boshqasi qo'shilishi mumkin (`server/src/ai/provider.ts`).

**Hozirgi bloker:** foydalanuvchida API kalit yo'q. Shu sababli AI oqimlari `mock` adapter bilan qurildi va test qilindi; real provayder bilan end-to-end tekshiruv `docs/requirements-matrix.md` da "tashqi shartga bog'liq" deb belgilanadi.

## 2. Qatlamlar va takrorlanmaslik qoidasi

```
mobile/lib/ui            ← faqat ko'rinish
mobile/lib/domain        ← lokal hisob (sana, sessiya holati) — server qoidasini takrorlamaydi
mobile/lib/data          ← sqlite, outbox, sync mijozi
        │ HTTP
server/src/api           ← REST (mobil)
server/src/mcp           ← MCP tools (tashqi AI)
server/src/ai            ← ichki AI (chat/import/review)
        └── hammasi → server/src/domain  ← YAGONA validator + proposal apply xizmati
server/src/db            ← migratsiya, repozitoriylar
```

Qoida: **reja o'zgarishi faqat `domain/proposal-service.ts` orqali qo'llanadi.** REST, MCP va ichki AI shu bitta funksiyani chaqiradi. Statistika faqat `domain/stats.ts` da deterministik hisoblanadi; AI hech qachon o'zi hisoblamaydi.

## 3. Ma'lumot egaligi

- **Telefon (SQLite):** reja snapshot'i (o'qish uchun), sessiyalar, qaydlar, outbox. Offline to'liq ishlaydi.
- **Server (Postgres):** haqiqat manbai — reja versiyalari, takliflar, manbalar, import hujjatlari, ruxsatlar. MCP faqat serverdagi sinxronlangan ma'lumotni ko'radi va `server_data_as_of` vaqtini qaytaradi.

## 4. Bosqichlar

| # | Natija | Holat |
|---|---|---|
| 1 | Repo, talablar matritsasi, domen modeli, DB migratsiyalari, ilova skeleti | ✅ |
| 2 | Lokal to'liq oqim: reja → amal → sessiya → natija → grafik, restartda saqlanish | ✅ |
| 3 | Hisob, backend, sync, versiyali taklif mexanizmi, offline/to'qnashuv | ✅ |
| 4 | AI: import/chat/sharh + MCP server | ✅ (mock adapter; real kalit kutilmoqda) |
| 5 | Qolgan V1 oqimlari: eslatmalar, ruxsatlar, eksport/o'chirish, a11y | ✅ |
| 6 | Integratsiya testlari, Android build, review topshirig'i | ✅ |

Har bosqich holati `docs/requirements-matrix.md` da ID bo'yicha dalil bilan yozilgan.
