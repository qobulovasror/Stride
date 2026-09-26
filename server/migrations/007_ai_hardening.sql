-- Importdan kelgan fakt foydalanuvchi tasdiqlagan fakt emas: keyingi promptlarda
-- ishonchli ko'rsatma sifatida ishlatilmasligi uchun alohida belgilanadi.
alter table profile_facts drop constraint profile_facts_confidence_check;
alter table profile_facts add constraint profile_facts_confidence_check
  check (confidence in ('user_confirmed', 'imported', 'ai_inferred'));
-- Foydalanuvchi keyin tahrirlagan/tasdiqlagan faktlar (updated_at o'zgargan) tegilmaydi.
update profile_facts set confidence = 'imported'
 where confidence = 'user_confirmed' and origin_id is not null and updated_at = created_at;

-- RFC 8707: token qaysi resurs uchun berilgani. MCP token faqat shu serverning /mcp yuzasiga.
alter table oauth_codes add column resource text;
alter table access_grants add column audience text;

-- OAuth 2.1: qisqa access token + aylanuvchi refresh token. Ulanish bitta qator bo'lib qoladi;
-- ishlatilgan refresh token qayta kelsa (o'g'irlik belgisi) ulanish bekor qilinadi.
alter table access_grants add column refresh_hash text unique;
alter table access_grants add column prev_refresh_hash text;
alter table access_grants add column refresh_expires_at timestamptz;
-- Tarmoqda yo'qolgan javobdan keyingi qayta urinish o'g'irlik deb hisoblanmasligi uchun.
alter table access_grants add column refreshed_at timestamptz;
-- Umumiy kunlik AI budjeti har so'rovda sanaladi.
create index ai_usage_date_idx on ai_usage (on_date);
create index access_grants_prev_refresh_idx on access_grants (prev_refresh_hash) where prev_refresh_hash is not null;
