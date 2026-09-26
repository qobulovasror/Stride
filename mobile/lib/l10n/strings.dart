/// O'zbekcha matnlar bir joyda; keyingi lokalizatsiyada `.arb` ga ko'chiriladi.
/// Bugun, Sessiya, Natijalar, Haftalik sharh va AI ekranlari shu yerda; qolganlari bosqichma-bosqich ko'chiriladi.
class S {
  // Navigatsiya
  static const today = 'Bugun';
  static const plan = 'Reja';
  static const ai = 'AI';
  static const results = 'Natijalar';
  static const settings = 'Sozlamalar';

  // Umumiy
  static const start = 'Boshlash';
  static const continueAction = 'Davom ettirish';
  static const save = 'Saqlash';
  static const cancel = 'Bekor qilish';
  static const close = 'Yopish';
  static const back = 'Orqaga';
  static const retry = 'Qayta urinish';
  static const done = 'Bajarildi';
  static const partial = 'Qisman bajarildi';
  static const skipped = 'O‘tkazildi';
  static const rest = 'Dam olish';
  static const moved = 'Ko‘chirildi';
  static const noRecord = 'Qayd yo‘q';
  static const planned = 'Rejalangan';
  static const loading = 'Yuklanmoqda…';
  static const add = 'Qo‘shish';
  static const edit = 'Tahrirlash';
  static const delete = 'O‘chirish';
  static const search = 'Qidirish';

  // Bugun
  static const nextAction = 'Navbatdagi amal';
  static const laterToday = 'Keyin';
  static const completedToday = 'Bugun bajarilgan';
  static const adjustToday = 'Bugunni moslash';
  static const noTimeToday = 'Vaqtim kam';
  static const restToday = 'Bugun dam olaman';
  static const backFromBreak = 'Tanaffusdan qaytdim';
  static const nothingToday = 'Bugunga rejalangan amal yo‘q.';
  static const howLabel = 'Qanday';
  static const whyLabel = 'Nega';
  static const sourceLabel = 'Manba';
  static const quickRecord = 'Tez qayd';
  static const minimalVariant = 'Yengilroq variant';
  static const preparation = 'Tayyorgarlik';
  static const constraintNote = 'Cheklov';
  static const equipment = 'Jihoz';

  // Sessiya
  static const session = 'Bajarish';
  static const plannedAmount = 'Rejada';
  static const actualAmount = 'Haqiqiy';
  static const setNo = 'Yondashuv';
  static const addSet = 'Yondashuv qo‘shish';
  static const restTimer = 'Dam taymeri';
  static const finish = 'Yakunlash';
  static const savePartial = 'Qisman saqlash';
  static const difficulty = 'Qiyinlik';
  static const note = 'Izoh';
  static const resumeSession = 'Yarim qolgan sessiyani davom ettirish';

  // Reja
  static const activeGoal = 'Faol maqsad';
  static const phases = 'Bosqichlar';
  static const importPlan = 'Reja kiritish';
  static const manualPlan = 'Qo‘lda yaratish';
  static const knowledge = 'Bilimlar';
  static const sources = 'Manbalar';
  static const versions = 'Versiyalar';
  static const rollback = 'Shu versiyaga qaytarish';
  static const draftPhase = 'Qoralama';
  static const confirmedPhase = 'Tasdiqlangan';
  static const phaseReviewDue = 'Bu bosqich muddati tugagan — qayta ko‘rib chiqing. Yuklama avtomatik oshirilmadi.';

  // Import
  static const importTitle = 'Rejani kiritish';
  static const importPaste = 'Matnni joylashtiring yoki JSON kiriting';
  static const importExtracting = 'Ajratilmoqda…';
  static const importReview = 'Tekshirish';
  static const importActivate = 'Faollashtirish';
  static const fromText = 'Matndan olindi';
  static const aiGuess = 'AI taxmini';
  static const unclear = 'Aniqlashtirish kerak';
  static const unmappedSegments = 'Ajratilmagan parchalar';
  static const keepAsKnowledge = 'Bilim sifatida saqlash';
  static const linkToAction = 'Amalga bog‘lash';
  static const ignoreSegment = 'Hisobga olmaslik';
  static const edited = 'Tuzatildi';
  static const importFixAction = 'Amalni tuzatish';
  static const importFixHint =
      'Tuzatish faollashtirishdan oldin qo\u2018llanadi: noto\u2018g\u2018ri qiymat sessiyalarga tushmaydi.';
  static const duplicateImport = 'Bu matn avval import qilingan. Yangi reja yaratilmadi.';
  static const overlapImport = 'Mavjud reja bilan ustma-ust tushadi. Dublikat o‘rniga bog‘lashni tanlang.';

  // Taklif
  static const proposals = 'Takliflar';
  static const proposalReview = 'O‘zgarishni ko‘rib chiqish';
  static const before = 'Oldin';
  static const after = 'Keyin';
  static const whyChange = 'Nega';
  static const assumptions = 'Taxminlar';
  static const effectiveFrom = 'Kuchga kirish sanasi';
  static const accept = 'Qabul qilish';
  static const reject = 'Qoldirish';
  static const rejectOnce = 'Faqat bu safar';
  static const rejectAlways = 'Yana tavsiya qilma';
  static const staleProposal = 'Reja shu orada yangilangan. Bu taklif eskirgan va qo‘llanmaydi.';
  static const unverifiedClaim = 'Tekshirilmagan da’vo';

  // AI
  static const aiChat = 'Suhbat';
  static const aiContext = 'AI men haqimda nimalarni biladi?';
  static const aiAsk = 'Savol yozing…';
  static const aiUnavailable = 'AI hozir javob bermadi. Matningiz saqlandi.';
  static const aiMock = 'Real AI provayderi sozlanmagan — javoblar o‘rinbosardan.';
  static const aiFact = 'Tasdiqlangan';
  static const aiInferred = 'AI taxmini';
  static const shareWithAi = 'AIga yuborilsin';
  static const aiWithheldTitle = 'AI bu qismlarni ko\u2018rmayapti';
  static const aiWithheldHint = 'Ulashishni sozlamalardan yoqishingiz mumkin.';
  static const weeklyReview = 'Haftalik sharh';

  // Natijalar
  static const coverage = 'Qayd qamrovi';
  static const period = 'Davr';
  static const unit = 'Birlik';
  static const noDataYet = 'Hali yetarli qayd yo‘q. Grafik o‘rniga nima qayd qilish kerakligi ko‘rsatilgan.';
  static const conflictRecords = 'Ikki xil qayd topildi';
  static const chooseRecord = 'Qaysi biri to‘g‘ri?';

  // Sozlamalar
  static const connections = 'AI yordamchisini ulash';
  static const revoke = 'Ulanishni bekor qilish';
  static const consents = 'Ma’lumot ulashish';
  static const reminders = 'Eslatmalar';
  static const quietHours = 'Jim vaqtlar';
  static const exportData = 'Ma’lumotni eksport qilish';
  static const deleteAccount = 'Hisobni o‘chirish';
  static const appearance = 'Ko‘rinish';
  static const paletteGreen = 'Yashil';
  static const paletteIndigo = 'Indigo';
  static const paletteTerracotta = 'Terrakota';
  static const themeSystem = 'Tizimga mos';
  static const themeLight = 'Yorug‘';
  static const themeDark = 'To‘q';
  static const reduceMotion = 'Harakatni kamaytirish';
  static const haptics = 'Vibratsiya';
  static const serverAddress = 'Server manzili';
  static const prayerSchedule = 'Namoz jadvali';

  // Holatlar
  static const offline = 'Internet yo‘q';
  static const offlineHint = 'Saqlangan reja ishlaydi. Qaydlar navbatda turadi.';
  static const pendingCount = 'Yuborilishi kutilayotgan qayd';
  static const failedTitle = 'Qabul qilinmagan qaydlar';
  static const failedHint =
      'Bu qaydlar serverga yozilmadi, lekin telefonda saqlanib turibdi. '
      'Ularni qayta yuborish, boshqa sessiyaga bog\u2018lash yoki o\u2018chirish mumkin.';
  static const failedRetry = 'Qayta yuborish';
  static const failedRelink = 'Boshqa sessiyaga bog\u2018lash';
  static const failedDiscard = 'O\u2018chirish';
  static const errorGeneric = 'Xatolik yuz berdi';
  static const permissionDenied = 'Eslatmalarga ruxsat berilmagan';
  static const permissionDeniedHint = 'Ilova ishlashda davom etadi. Ruxsatni tizim sozlamalaridan yoqishingiz mumkin.';
  static const emptyPlan = 'Hali reja yo‘q';
  static const emptyPlanHint = 'Rejani matndan kiritishingiz yoki qo‘lda yaratishingiz mumkin.';

  // Kirish
  static const signIn = 'Kirish';
  static const signUp = 'Hisob yaratish';
  static const signOut = 'Chiqish';
  static const email = 'E-pochta';
  static const password = 'Parol';
  static const welcomeTitle = 'Rejangizni tushunib bajaring';
  static const welcomeBody =
      'Maqsad, bosqich va bugungi amal bir joyda. Har bir amal qanday bajarilishi, nega kerakligi va qayerdan kelgani saqlanadi.';
  static const seeSample = 'Namunani ko‘rish';

  // Bugun va sessiya
  static const importPlanCta = 'Reja kiritish';
  static const manualPlanCta = 'Qo‘lda reja tuzish';
  static const trySample = 'Namuna rejani sinab ko‘rish';
  static const todayAllDone = 'Bugungi rejalangan amallar yakunlandi.';
  static const todayMinimal = 'Bugun yengil variant';
  static const cueLabel = 'Qachon';
  static const reviewAndFix = 'Ko‘rish va tuzatish';
  static const skipWhy = 'Nima xalaqit berdi? (ixtiyoriy)';
  static const skipNoReason = 'Aytmayman';
  static const skipTime = 'Vaqt yetmadi';
  static const skipFatigue = 'Charchoq yoki uyqusizlik';
  static const skipPain = 'Og‘riq yoki kasallik';
  static const skipMotivation = 'Xohish bo‘lmadi';
  static const skipEnvironment = 'Sharoit yoki jihoz yo‘q';
  static const skipForgot = 'Esdan chiqdi';
  static const sessionAutosave = 'Chiqib ketsangiz ham sessiya saqlanadi va keyin davom ettiriladi.';
  static const noExerciseQuantity = 'Mashq miqdori rejada ko‘rsatilmagan. Natijani izohda yozishingiz mumkin.';
  static const removeLastSet = 'Oxirgi yondashuvni o‘chirish';
  static const sleepBedtime = 'Uyquga yotgan vaqt';
  static const sleepWake = 'Uyg‘ongan vaqt';
  static const sleepSegments = 'Uyqu bo‘laklari';
  static const sleepSecondHint = 'Bomdod uchun uyg‘onish bo‘lsa, ikkinchi bo‘lak qo‘shing.';
  static const sleepAddSegment = 'Bo‘lak qo‘shish';
  static const sleepSaved = 'Uyqu qaydi saqlandi';
  static const sleepSave = 'Uyqu qaydini saqlash';
  static const noMeals = 'Rejada taom ko‘rsatilmagan.';
  static const mealSubstitute = 'Mos almashtirish (ixtiyoriy)';
  static const noInstructions = 'Yo‘riqnoma kiritilmagan.';
  static const spiritualNote = 'Qayd ixtiyoriy. Ball yoki musobaqa yo‘q.';
  static const noSteps = 'Qadamlar kiritilmagan.';
  static const reps = 'Takror';
  static const difficultyLabels = ['', 'Juda oson', 'Oson', 'O‘rtacha', 'Qiyin', 'Juda qiyin'];

  // Natijalar, haftalik sharh va AI
  static const resultsEmptyHint = 'Bugungi amalni bajarib qayd qilsangiz, shu yerda haqiqiy natija ko‘rinadi.';
  static const statuses = 'Holatlar';
  static const byWeek = 'Haftalar bo‘yicha';
  static const notesTitle = 'Izohlar';
  static const measurements = 'O‘lchovlar';
  static const sleepTitle = 'Uyqu';
  static const consistency = 'Izchillik';
  static const consistencyHint = 'Odat bir necha oyda shakllanadi; bitta o‘tkazib yuborish natijani buzmaydi.';
  static const aiInputHint = 'Savolingizni yozing';
  static const aiExamples = 'Masalan: "Bu mashq nima uchun kerak?" yoki "Ertaga 15 daqiqa vaqtim bor — kunimni mosla."';
  static const helpful = 'Foydali';
  static const notHelpful = 'Foydasiz';
  static const askAdjustPrompt = 'Haftalik natijalarim asosida rejamni moslashni taklif qil. O‘zgartirish kerak bo‘lmasa, shuni ayt.';
  static const aiAnswer = 'AI javobi';
  static const reviewTitle = 'Sharh';
  static const reviewAiNote = 'Matnni AI yozdi; raqamlar ilova hisobidan.';
  static const reviewNoAi = 'AI hozir matn yozmadi. Statistika yuqorida.';
  static const askAdjust = 'Rejani moslash kerakmi? AI dan so‘rash';
  static const askAdjustHint = 'Taklif bo‘lsa, avval ko‘rib chiqasiz — o‘zingiz qabul qilmaguncha reja o‘zgarmaydi.';
  static const reviewLimits = 'Agar qayd kam bo‘lsa, xulosa cheklanadi. "O‘zgartirish kerak emas" ham to‘liq natija.';

  static String statusLabel(String status) => switch (status) {
        'done' => done,
        'partial' => partial,
        'skipped' => skipped,
        'rest' => rest,
        'moved' => moved,
        'no_record' => noRecord,
        _ => planned,
      };

  static String domainLabel(String domain) => switch (domain) {
        'exercise' => 'Mashq',
        'nutrition' => 'Ovqatlanish',
        'sleep' => 'Uyqu',
        'screen' => 'Ekran vaqti',
        'spiritual' => 'Ma’naviy amal',
        _ => 'Boshqa',
      };
}
