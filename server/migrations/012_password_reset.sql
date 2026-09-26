-- Parolni tiklash kodi: faqat HMAC saqlanadi, bir martalik, qisqa muddatli, urinishlar cheklangan.
create table password_resets (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references users(id) on delete cascade,
  code_hash  text not null,
  attempts   int not null default 0,
  expires_at timestamptz not null,
  used_at    timestamptz,
  created_at timestamptz not null default now()
);
create index password_resets_user_idx on password_resets (user_id, created_at desc);
