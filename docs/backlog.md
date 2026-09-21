# Backlog — V1 dan tashqarida qolgan takliflar

Qurish topshirig'i: *"Mahsulot hujjatining 15-bo'limidagi takliflardan UX hujjatida konkret oqimga
aylantirilganlarini V1ga kirit. Qolgan takliflarni alohida backlogda ko'rsat; barcha taklifni
avtomatik yangi majburiyatga aylantirma."*

Quyida shu ajratish. **Hech bir bandi V1 majburiyati emas** — bular keyingi qarorlar uchun ro'yxat.

## A. §15 ning yetti qismi: V1 ga nima kirdi

| # | Qism | UX hujjatidagi oqim | V1 holati |
|---|---|---|---|
| 1 | Vazifaga aylanmaydigan bilimlar | UX §3: "Reja ichidagi qidiruvdan va tegishli amaldan ochiladi" | ✅ Kiritildi — `knowledge_cards`, import qarorlari, Reja → Bilimlar |
| 2 | Foydalanuvchi boshqaradigan AI konteksti | UX §8: "AI men haqimda nimalarni biladi?" oynasi | ✅ Kiritildi — `profile_facts`, ulashish tanlovi, amal qilish muddati |
| 3 | AI-siz to'liq qo'lda boshqarish | UX §7: "AI mavjud bo'lmasa ham qo'lda boshqarish mumkin" | ✅ Kiritildi — qo'lda reja/amal yaratish va tahrirlash |
| 4 | Sohaga mos bajarish oqimlari | UX §6: mashq / ovqat / uyqu / ma'naviy amal | ✅ Kiritildi (kichik shaklda) — to'rt soha uchun alohida bajarish bo'limlari |
| 5 | Maqsad hayot davri va ustuvorligi | UX da **konkret oqim yo'q** (faqat eslatib o'tilgan) | ⚠️ Qisman — holatlar va ustuvorlik bazada va API da; UI yo'q → §B1 |
| 6 | AI taklifiga munosabatni eslab qolish | UX §8: "faqat bu safar" / "yana tavsiya qilma" | ✅ Kiritildi — sabab, doimiylik tanlovi, bekor qilish |
| 7 | Manba eskirganda rejaga ta'siri | UX da **konkret oqim yo'q** | ⚠️ Qisman — maydonlar va `GET /v1/sources/:id/affected`; UI yo'q → §B2 |

## B. Aniqlashtirish kerak bo'lgan qismlar (UX oqimi yozilmagan)

### B1. Bir nechta maqsad va kunlik vaqt budjeti
§15.5 aytadi: "Bir nechta reja kunlik vaqt budjetini bo'lishadi; AI qisqartirish variantini izohlaydi,
foydalanuvchi tanlaydi." Hozir: `detectConflicts` sig'imdan oshishni **aniqlaydi va taklif oynasida
ko'rsatadi**, lekin ekranda maqsadlar ustuvorligini boshqarish va budjet taqsimlash oqimi yo'q.

Kerak: maqsad ustuvorligi ekrani, kunlik budjet sozlamasi, to'qnashuv paytida qaysi maqsad
ustun turishini tanlash. Bu yangi UX qarori — shu sababli V1ga kiritilmadi.

### B2. Eskirgan manbaning ta'sirini ko'rish
§15.7 maydonlari (tekshirilgan sana, holat, bog'langan amallar) bazada bor va API qaytaradi.
Yetishmayotgani: "Manbalar" ekrani, manba holatini o'zgartirish va ta'sirlangan amallar ro'yxati.

### B3. Takrorlanuvchi amal tahririning doirasi
§15 oxiri: "faqat bugun / bundan keyingi takrorlar / bosqich qoidasi". Server tomonida
`scope` maydoni bor va taklif oynasida ko'rinadi, lekin **qo'lda tahrirda** doira tanlash
UI si yo'q — hozir har tahrir `future_occurrences` sifatida qo'llanadi.

### B4. Tarixiy qaydni tuzatish alohida amal sifatida
Hozir o'tgan sessiyani ochib qayta qayd qilish mumkin, lekin "tarixni tuzatish" alohida,
ogohlantirishli oqim emas.

### B5. Bir kunlik chetlanishlar orasidagi to'qnashuv
Ikki `today` doirasidagi taklif bir kunda bir amalga zid qiymat qo'ysa, oxirgi qabul
qilingani ustun keladi. Chetlanishlar uchun alohida to'qnashuv oqimi (ikkalasini
ko'rsatib tanlatish) hali yo'q — reja versiyalarida bunday oqim bor.

### B6. Backup/restore ning to'liq shakli
Eksport butun ma'lumotni beradi; import faqat reja qismini tiklaydi. Bajarish qaydlari,
manbalar va takliflar tarixini qaytarish oqimi yo'q.

## C. Mahsulot rejasi §11 da ochiq "keyingi kengayish" deb belgilangan

| Band | Sabab |
|---|---|
| iOS, web, desktop | §11: keyingi kengayish |
| Share menyusi, ovoz va boshqa hujjat turlari | §11 / UX §10: "keyingi kichik versiya" |
| Tayyor dasturlar kutubxonasi va murabbiy vositalari | §11 |
| Katta litsenziyalangan mashq/video kutubxonasi | §11 |
| Murakkab multimodal coaching | §11 |
| Kengaytirilgan avtomatlashtirish va boshqa integratsiyalar | §11 |
| Health Connect, kalendar, wearable, kengroq backup | §11 |
| Chuqur bog'liqlik tahlili (korrelatsiyalar) | §8: "yetarli ma'lumotdan keyin" |
| Tekshirilgan avtomatik namoz taqvimi provayderi | §6: "aniqligi va foydalanish shartlari tekshirilgach" |
| Instagram/ekran vaqtini avtomatik o'qish, ilova bloklash | §11: "V1da qo'lda qayd kifoya" |

## D. UX rejasi §10 da bosqichi belgilangan Android imkoniyatlari

| Imkoniyat | UX hujjatidagi bosqich | Holat |
|---|---|---|
| Edge-to-edge, Predictive Back, lokal eslatma, kanal/jim vaqt, a11y | V1 | Kiritildi (eslatmalar qurilmada sinalmagan) |
| Home-screen widget | "Yadro sinovidan keyin" | Qilinmadi |
| Share menyusi va shortcut | "Keyingi kichik versiya" | Qilinmadi |
| Dynamic color | "Keyingi kichik versiya" | Qilinmadi |
| Tablet/foldable layout | "Keyin; holatni saqlash V1dan" | Layout qilinmadi; holat saqlanadi |

## E. Ommaviy nashrdan oldin hal qilinishi kerak (mahsulot rejasi §15 oxiri)

Bular texnik emas, tashkiliy qarorlar — kod bilan hal qilinmaydi:

- Kontentni tekshirish uchun javobgar shaxs/jarayon
- Xato tavsiyani bildirish va tuzatish yo'li
- Bepul/pullik imkoniyatlar va AI xarajatini kim qoplashi
- Google Play sog'liq deklaratsiyasi, privacy policy, ma'lumot oshkoraligi
