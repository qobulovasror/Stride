-- `002` migratsiyasi mavjud chat xabarlariga bo'sh `context_scopes` bergan edi.
-- Bo'sh to'plam har qanday ruxsatlar to'plamining qismi bo'lgani uchun
-- (`'{}' <@ anything` = true) ular ruxsat bekor qilinganda ham AI kontekstiga
-- qaytar edi. Qaysi doiralar bilan tuzilgani noma'lum — ularni ochiq belgilaymiz.
--
-- `legacy_unknown` hech qachon berilmaydigan doira, shuning uchun bu xabarlar
-- odatda kontekstga kirmaydi; barcha mazmun doiralari yoqilgan holatdagina
-- kiritiladi (u holda yashiriladigan narsaning o'zi yo'q).
update chat_messages
   set context_scopes = array['legacy_unknown']
 where context_scopes = '{}'
   and created_at < now();
