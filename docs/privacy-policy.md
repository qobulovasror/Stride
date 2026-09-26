# Stride — maxfiylik siyosati (QORALAMA)

Versiya: **2026-09-26** · Holat: yuridik ko'rikdan o'tmagan qoralama. Ommaviy nashrdan oldin
ma'lumotlar himoyasi bo'yicha mutaxassis tekshirishi shart (`docs/backlog.md` §E).

Ilovadagi rozilik oynasi shu versiya raqamiga bog'langan (`server/src/api/auth-routes.ts`
→ `PRIVACY_VERSION`, `mobile/lib/l10n/privacy.dart`). Matn o'zgarsa versiya ham o'zgaradi
va foydalanuvchidan qayta rozilik so'raladi.

## 1. Qanday ma'lumot yig'iladi

| Toifa | Misol | Nega kerak |
|---|---|---|
| Hisob | e-pochta, parol hashi, vaqt mintaqasi | Kirish va sanalarni to'g'ri hisoblash |
| Reja | maqsad, bosqich, amallar, import qilingan matn | Xizmatning asosi |
| **Sog'liq ma'lumoti** (GDPR 9-modda) | mashq natijalari, uyqu, ovqatlanish, o'lchovlar, izohlar | Bajarishni kuzatish va statistika |
| **Diniy ma'lumot** (GDPR 9-modda) | namoz vaqtlari va ma'naviy amallar qaydi | Foydalanuvchi o'zi kiritgan reja qismi |
| Texnik | qurilma identifikatori, sinxronlash vaqti, audit izi | Offline sinxronlash va xavfsizlik |

Joylashuv, kontaktlar, reklama identifikatori **yig'ilmaydi**.

## 2. Huquqiy asos

- Sog'liq va diniy ma'lumot — **aniq rozilik** (GDPR 9(2)(a)). Ro'yxatdan o'tishda alohida
  katakcha bilan so'raladi, oldindan belgilanmagan. Rozilik vaqti va siyosat versiyasi saqlanadi.
- Hisob ma'lumoti — shartnomani bajarish (6(1)(b)).
- Xizmat 16 yoshdan kichiklar uchun mo'ljallanmagan (8-modda); ro'yxatda yosh tasdiqlanadi.

## 3. AI bilan ulashish

AI provayderiga (Anthropic) ma'lumot faqat **Sozlamalar → Ma'lumot ulashish** da yoqilgan
doiralar bo'yicha yuboriladi. Standart holatda sog'liq va ma'naviy bo'lim **yopiq**.
Xuddi shu qoida ulangan tashqi AI yordamchilari (MCP) uchun ham amal qiladi.
AI faqat taklif beradi; reja siz tasdiqlamaguncha o'zgarmaydi. AI tibbiy maslahat bermaydi.

## 4. Saqlash va xavfsizlik

- Server ma'lumotlari PostgreSQL da; zaxiralar shifrlangan, 30 kun saqlanadi (`docs/operations.md`).
- Telefonda: sessiya tokeni Android Keystore bilan shifrlangan; ilova ma'lumoti Google zaxirasiga tushmaydi.
- Parollar scrypt bilan hashlanadi; tokenlar bazada HMAC ko'rinishida.

## 5. Huquqlaringiz

| Huquq | Qanday |
|---|---|
| Ko'rish va ko'chirish (15, 20-moddalar) | Sozlamalar → Ma'lumotni eksport qilish (JSON) |
| Tuzatish (16) | Reja, qaydlar va AI konteksti ilovada tahrirlanadi |
| O'chirish (17) | Sozlamalar → Hisobni o'chirish — darhol; zaxiralardan 30 kun ichida |
| Roziligini qaytarib olish (7(3)) | AI ulashish — Sozlamalarda istalgan payt. Sog'liq/diniy ma'lumotni saqlashga rozilikni qaytarish xizmatning asosini olib tashlagani uchun hisobni o'chirish orqali amalga oshadi |

Hisob o'chirilganda audit izida faqat "hisob o'chirildi" yozuvi shaxs bilan bog'lanmagan holda qoladi.

## 6. Tibbiy ogohlantirish

Stride — reja bajarishni kuzatish vositasi, tibbiy xizmat emas. Og'riq, jarohat, ko'krak og'rig'i,
bosh aylanishi yoki ovqatlanish bilan bog'liq muammo bo'lsa, mashg'ulotni to'xtating va shifokorga
murojaat qiling. Shoshilinch holatda: **103**.

## 7. Aloqa

Nashrdan oldin to'ldiriladi: ma'lumotlar nazoratchisi nomi, manzili va e-pochtasi.
