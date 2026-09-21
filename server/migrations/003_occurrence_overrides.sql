-- "Faqat bugun" doirasidagi chetlanish: reja versiyasi o'zgarmaydi,
-- faqat shu sanadagi sessiya ustiga maydonlar qo'yiladi.
alter table scheduled_occurrences add column overrides jsonb;
alter table scheduled_occurrences add column cancelled_at timestamptz;

-- Reja o'zgarganda sessiya jismonan o'chirilmaydi (offline qayd kechikib kelishi mumkin).
alter table scheduled_occurrences add column archived_at timestamptz;
create index occurrences_active_idx on scheduled_occurrences (user_id, scheduled_date)
  where archived_at is null;

-- Taklif faqat bugungi chetlanish sifatida qo'llanganini ajratib turadi.
alter table change_proposals add column applied_as text
  check (applied_as in ('plan_version', 'occurrence_override'));
