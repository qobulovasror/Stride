# Platforma qarorlari (P17.4–17.5)

Sana: 2026-09-27. Bu bandlar native qurilish (Android SDK/NDK, qurilmada sinov) yoki dizayn
tizimi qarorini talab qiladi. Ular shu bosqichda kodga kiritilmadi — sababi va keyingi
qadam quyida.

| Band | Qaror | Sabab | Keyingi qadam |
|---|---|---|---|
| Dynamic color (Android 12+) | **Qilinmaydi** (hozircha) | Rang tokenlari WCAG bo'yicha tekshirilgan (`test/contrast_test.dart`: matn ≥ 4.5:1, grafika ≥ 3:1). Fon rasmidan olingan palitra bu kafolatni buzadi; holat ranglari (bajarildi/qisman) ma'nosini yo'qotadi | Kerak bo'lsa: faqat urg'u (accent) rangini dynamic qilib, har kombinatsiyani ish vaqtida kontrastga tekshirib, yetmasa standartga qaytish |
| SQLCipher (lokal bazani shifrlash) | **Keyingi versiyada** | `sqflite_sqlcipher` native kutubxona talab qiladi; bu muhitda NDK/CMake bilan qurilish muammosi bor (`docs/review-handoff.md` §8, NDK bandi). Hozirgi himoya: `allowBackup=false`, token Keystore'da, Android fayl darajasidagi shifrlash | Haqiqiy build muhitida `sqflite_sqlcipher` + kalit Keystore'da; migratsiya: eski bazani o'qib shifrlangan nusxaga ko'chirish |
| Home-screen widget | **Keyingi versiyada** | UX rejasida "yadro sinovidan keyin"; `home_widget` + Kotlin `AppWidgetProvider` va qurilmada sinov kerak | Bugungi navbatdagi amal + "Boshlash" deep link |
| Share menyusi (matnni import qilish) | **Keyingi versiyada** | `receive_sharing_intent` + manifest intent-filter; qurilmada sinov kerak | Ulashilgan matn → Import ekrani (matn oldindan to'ldirilgan) |
| Health Connect | **Keyingi versiyada** | Play'ning sog'liq ruxsatlari deklaratsiyasi va maxfiylik siyosatining yuridik ko'rigi talab qilinadi (`docs/backlog.md` §E); GDPR 9-modda rozilik oqimini kengaytirish kerak | Faqat o'qish: uyqu va qadamlar; alohida rozilik; qo'lda qayd bilan to'qnashuvni ko'rsatish |
| Planshet/keng ekran | **Qilindi** | Material 3 moslashuvchan navigatsiya: ≥ 600 dp da `NavigationRail`, kontent eni 840 dp bilan cheklangan | Qurilmada (foldable) ko'rish |
