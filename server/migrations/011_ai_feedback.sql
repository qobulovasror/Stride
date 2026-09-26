-- Amershi G15: AI javobiga foydalanuvchi bahosi (foydali / foydasiz).
alter table chat_messages add column feedback smallint check (feedback in (-1, 1));
alter table chat_messages add column feedback_at timestamptz;

-- Qisman qabul (Amershi G9): qaysi operatsiyalar qo'llangani saqlanadi, qolganlari tarixda ko'rinadi.
alter table change_proposals add column accepted_ops int[];
