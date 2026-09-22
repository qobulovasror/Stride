# Ekran suratlari

Muhit: Android emulatori **Pixel_7**, Android 16 (API 36), 1080×2400, yorug' mavzu, standart shrift.
Sana: 2026-09-21. Server: `mock` AI provayderi (real kalit yo'q).

| Fayl | Nima ko'rsatadi |
|---|---|
| `01-welcome.png` | Birinchi ochish: bir jumlada qiymat, namunaviy kun, hisob yo'llari |
| `03-import-review.png` | Import tekshiruvi: ajratilgan amallar, "Matndan olindi" belgisi, har biri uchun asl matn parchasi |
| `04-import-unmapped.png` | Cheklovlar va bilim kartasi — vazifaga aylanmagan paragraf yo'qolmadi |
| `05-today.png` | Bugun: vaqt → vazifa → Qanday/Nega/Manba → Boshlash. Dekorativ hafta qatori yo'q |
| `06-action-detail.png` | Amal tafsiloti: uch qatlam yopiq holatda |
| `07-source.png` | Manba qatlami ochiq: importdagi asl matn parchasi va "havola borligi tasdiq emas" izohi |
| `08-session.png` | Bajarish rejimi: qiyinlik, izoh, Yakunlash / Qisman saqlash / O'tkazildi |
| `09-today-after.png` | Qayddan keyin "Bugun bajarilgan" yig'ilgan guruh |
| `10-results.png` | Natijalar: davr, birlik, qayd qamrovi, holatlar, haftalik ustunlar |

`02-today-empty.png` — reja qo'shilgunga qadar bo'sh holat (soxta grafik yo'q).

## Review tuzatishlaridan keyin (2026-09-21, ikkinchi yurish)

| Fayl | Nima ko'rsatadi |
|---|---|
| `11-results-after-fix.png` | Qayddan keyin Natijalar **pastga tortmasdan** yangilandi (statsProvider invalidatsiyasi) |
| `12-reminders.png` | Ruxsat berilgach "Eslatmalar yoqilgan" va rejalashtirilgan signallar soni |
| `13-notification.png` | Haqiqiy OS bildirishnomasi: "Nonushta · 15:40 · 15 daqiqa", Boshlash / Keyinga surish |
| `14-notification-opens-action.png` | Bildirishnoma bosilganda aynan o'sha amal ochildi |

Eslatma: `03`/`04`/`05` dagi amal nomlari uzun, chunki `mock` ajratgich qoidaga asoslangan.
Real AI provayderi bilan nomlar toza bo'ladi — bu mock cheklovi, mahsulot qarori emas.

## S6 qabul testi (2026-09-22, emulator-5554)

Ssenariy: `pm clear` bilan bo'sh lokal baza → serverda **faqat ertangi** amal
(`2026-09-22 00:20`, lead 10 daqiqa) → kirish → ilova HOME bilan fonga
(force-stop ishlatilmadi).

| Fayl | Nima ko'rsatadi |
|---|---|
| `15-s6-reminders-scheduled.png` | Sozlamalar › Eslatmalar: "Rejalashtirilgan signallar: 1" — bugun amal bo'lmasa ham |
| `16-s6-today-empty.png` | Bugun ekrani bo'sh ("Bugunga rejalangan amal yo'q") — signal bugungi keshdan kelmagan |
| `17-s6-reminder-fired.png` | 00:11 da fonda kelgan bildirishnoma: "Ertangi tungi amal · 00:20 · 10 daqiqa" |

## T2 (2026-09-22)

| Fayl | Nima ko'rsatadi |
|---|---|
| `18-t2-offline-details.png` | Eslatma sinxronidan **keyin**, tarmoq o'chirilgan holatda amal tafsilotlari (qadamlar, jihoz, yengilroq variant) keshda saqlanib qolgan |
