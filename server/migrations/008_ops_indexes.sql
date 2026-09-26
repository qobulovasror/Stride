-- Sinxronlash, takliflar ro'yxati va importlar uchun foydalanuvchi bo'yicha indekslar.
create index if not exists occurrences_user_updated_idx on scheduled_occurrences (user_id, updated_at);
create index if not exists change_proposals_user_created_idx on change_proposals (user_id, created_at desc);
create index if not exists plans_user_idx on plans (user_id, updated_at desc);
create index if not exists import_sessions_user_idx on import_sessions (user_id, created_at desc);
create index if not exists import_sessions_doc_idx on import_sessions (raw_document_id, created_at desc);

-- Hisob o'chirilganda audit izi yo'qolmasin (o'chirish yozuvining o'zi ham): user_id bo'shatiladi.
alter table audit_log drop constraint audit_log_user_id_fkey;
alter table audit_log add constraint audit_log_user_id_fkey
  foreign key (user_id) references users(id) on delete set null;
