-- Chat xabari qaysi ulashish doiralari bilan tuzilganini saqlaydi.
-- Ruxsat bekor qilinsa, o'sha doiraga tayangan eski xabarlar AI kontekstiga qaytmaydi.
alter table chat_messages add column context_scopes text[] not null default '{}';
