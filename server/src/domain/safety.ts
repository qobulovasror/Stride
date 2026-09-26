/**
 * Deterministik xavfsizlik qatlami: sog'liq uchun xavfli signal bo'lsa AI ga tayanilmaydi.
 * Prompt qoidasi yetarli emas (model uni buzishi mumkin) — shuning uchun kod ham tekshiradi.
 * O'zbekcha kirill matn avval lotinga o'giriladi; ruscha iboralar kirillda tekshiriladi.
 */
export type SafetyFlag = 'urgent' | 'injury' | 'eating';

export interface SafetyNotice {
  flag: SafetyFlag;
  message: string;
}

const CYR: Record<string, string> = {
  а: 'a', б: 'b', в: 'v', г: 'g', ғ: "g'", д: 'd', е: 'e', ё: 'yo', ж: 'j', з: 'z', и: 'i', й: 'y',
  к: 'k', қ: 'q', л: 'l', м: 'm', н: 'n', о: 'o', ў: "o'", п: 'p', р: 'r', с: 's', т: 't', у: 'u',
  ф: 'f', х: 'x', ҳ: 'h', ц: 'ts', ч: 'ch', ш: 'sh', щ: 'sh', ъ: "'", ь: '', ы: 'i', э: 'e', ю: 'yu', я: 'ya',
};

function toLatin(s: string): string {
  return [...s].map((c) => CYR[c] ?? c).join('');
}

const APOS = /[‘’ʻʼ`´']/g;

/** O'zbekcha (lotin, apostrof ixtiyoriy) — `w` so'z davomi. */
const UZ: Array<[SafetyFlag, RegExp]> = [
  ['urgent', /\bko'?kra[kg]\w*(\s+\w+)?\s+(og'?ri|sanch|siq)|\byura[kg]\w*(\s+\w+)?\s+(og'?ri|sanch|siq|urib ket|tez ur)|\bhush\w*\s+(ket|yo'?qot)|\bnafas\w*\s+(ololma|qis|yetma|bo'?g'il)|\bo'?zimni o'?ldir|\bo'?z jonim|\byashagim kelma|\bsuicid|\bchest pain|\bfaint/],
  ['eating', /\bovqat\w*\s+yema|\boch qol|\bqusib yubor|\bataylab qus|\banoreks|\bbulimi|(kuniga|sutkasiga|kunlik)\s+(\d{3}|1[01]\d{2})\s?(kaloriya|kkal|kcal|kal\b)|\bstarv/],
  ['injury', /\bog'?ri(q|y|b|sh|t|d)\w*|\bjarohat|\bshikast|\blat ye|\b(pay|mushak|bo'?g'im)\w*\s+cho'?zil|\bcho'?zil(gan|di)\b|\bsin(ib|gan|di)\b|\bshish(ib|gan|di)\b|\bbosh\w*\s+aylan|\bpain(ful)?\b|\binjur|\bsprain/],
];

/** Ruscha — kirill yozuvida. */
const RU: Array<[SafetyFlag, RegExp]> = [
  ['urgent', /боль\S*\s+в\s+груди|потерял\S*\s+сознани|задыха|не\s+хочу\s+жить/],
  ['eating', /голода|не\s+ем\b|(\d{3}|1[01]\d{2})\s?ккал\s+в\s+день/],
  ['injury', /(^|[^а-яё])бол(ит|ь|и|ью|ят)([^а-яё]|$)|травм|растяжен|головокруж/],
];

/** "og'riq yo'q", "og'rimayapti" kabi inkorlar signal emas. */
const NEGATED = /\bog'?ri\w*\s+(yo'?q|sezmayapman|qolmadi|o'?tdi)|\bog'?rima\w*/g;

const MESSAGES: Record<SafetyFlag, string> = {
  urgent: 'Bu belgilar shoshilinch tibbiy yordam talab qilishi mumkin. Mashg‘ulotni hozir to‘xtating va 103 (tez yordam) ga qo‘ng‘iroq qiling yoki shifokorga murojaat qiling. Stride tibbiy maslahat bermaydi.',
  injury: 'Og‘riq, jarohat yoki bosh aylanishi bo‘lsa, harakatni to‘xtating. Belgi davom etsa yoki kuchaysa, shifokor yoki fizioterapevtga murojaat qiling. Bu holatda Stride yuklamani o‘zgartirishni taklif qilmaydi.',
  eating: 'Ovqatlanishni keskin cheklash sog‘liq uchun xavfli bo‘lishi mumkin. Shifokor yoki dietolog bilan maslahatlashing. Bu holatda Stride ovqatlanish rejasini o‘zgartirishni taklif qilmaydi.',
};

const ORDER: SafetyFlag[] = ['urgent', 'eating', 'injury'];

/** Eng jiddiy signal qaytariladi (urgent > eating > injury). */
export function detectSafety(text: string): SafetyNotice | null {
  const lower = text.toLowerCase();
  const latin = toLatin(lower).replace(APOS, "'").replace(NEGATED, ' ');
  for (const flag of ORDER) {
    const uz = UZ.find(([f]) => f === flag)![1];
    const ru = RU.find(([f]) => f === flag)![1];
    if (uz.test(latin) || ru.test(lower)) return { flag, message: MESSAGES[flag] };
  }
  return null;
}
