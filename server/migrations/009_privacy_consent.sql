-- GDPR 9(2)(a): sog'liq va diniy ma'lumotni SAQLASH uchun aniq rozilik (AIga ulashish
-- ruxsatlaridan alohida). Qachon, qaysi siyosat versiyasiga rozi bo'lingani qayd etiladi.
alter table users add column privacy_version text;
alter table users add column privacy_accepted_at timestamptz;
alter table users add column special_data_consent_at timestamptz;
alter table users add column age_confirmed_at timestamptz;
