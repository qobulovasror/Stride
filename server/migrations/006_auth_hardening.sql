-- Hisob bo'yicha kirish urinishlari: IP almashtirib parol taxmin qilishni to'xtatadi.
alter table users add column failed_logins int not null default 0;
alter table users add column locked_until timestamptz;

-- Mobil tokenlar muddatsiz edi. Endi sirg'aluvchi muddat: har foydalanishda uzayadi.
update access_grants set expires_at = now() + interval '60 days'
 where kind = 'mobile' and expires_at is null and revoked_at is null;
