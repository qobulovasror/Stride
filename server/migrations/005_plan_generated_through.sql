-- Ufq qamrovi sessiyalarning `scheduled_date` idan olinardi. Foydalanuvchi bitta
-- sessiyani uzoqqa ko'chirsa yoki rejada kelajakdagi yagona (`once`) amal bo'lsa,
-- generator "reja o'sha sanagacha tayyor" deb hisoblab, kundalik amallarni
-- yaratishni to'xtatardi.
--
-- Qamrov endi alohida saqlanadi: sessiya sanasidan mustaqil.
alter table plans add column generated_through date;

-- Mavjud rejalar uchun bo'sh qoldiramiz: keyingi o'qishda bugundan boshlab
-- idempotent to'ldiriladi (occurrence_key unikal, dublikat bo'lmaydi).
