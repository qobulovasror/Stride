/// Maxfiylik siyosati versiyasi — server `PRIVACY_VERSION` bilan bir xil (`docs/privacy-policy.md`).
const privacyVersion = '2026-09-26';

const privacySummary = '''Stride sog‘liq (mashq, uyqu, ovqatlanish) va diniy (ma’naviy amallar, namoz vaqtlari) ma’lumotlaringizni rejangizni kuzatish uchun serverda saqlaydi.

• AIga faqat siz Sozlamalar → Ma’lumot ulashish da yoqqan qismlar yuboriladi; standart holatda sog‘liq va ma’naviy bo‘lim yopiq.
• Ma’lumotni istalgan vaqtda eksport qilish yoki hisobni butunlay o‘chirish mumkin.
• Joylashuv, kontaktlar va reklama identifikatori yig‘ilmaydi.
• Xizmat 16 yoshdan kichiklar uchun emas.''';

const medicalDisclaimer = 'Stride tibbiy xizmat emas va tashxis qo‘ymaydi. Og‘riq, jarohat, ko‘krak og‘rig‘i, '
    'bosh aylanishi yoki ovqatlanish bilan bog‘liq muammo bo‘lsa, mashg‘ulotni to‘xtating va shifokorga '
    'murojaat qiling. Shoshilinch holatda: 103.';

/// Server kutadigan rozilik obyekti. Faqat foydalanuvchi uchala katakni ham belgilagandan keyin yuboriladi.
Map<String, Object> privacyConsentPayload() => {
      'privacyVersion': privacyVersion,
      'specialCategoryData': true,
      'ageOver16': true,
    };
