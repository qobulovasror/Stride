-- Stride core schema.
-- Naming: snake_case, plural tables. Every user-owned row carries user_id for isolation.

create table users (
  id            uuid primary key default gen_random_uuid(),
  email         text not null,
  password_hash text not null,
  display_name  text,
  timezone      text not null default 'Asia/Tashkent',
  locale        text not null default 'uz',
  created_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
create unique index users_email_active_uq on users (lower(email)) where deleted_at is null;

-- ---------------------------------------------------------------- auth

create table oauth_clients (
  id            text primary key,
  name          text not null,
  redirect_uris text[] not null default '{}',
  is_public     boolean not null default true,
  created_at    timestamptz not null default now()
);

create table oauth_codes (
  code_hash      text primary key,
  client_id      text not null references oauth_clients(id) on delete cascade,
  user_id        uuid not null references users(id) on delete cascade,
  scopes         text[] not null,
  redirect_uri   text not null,
  code_challenge text not null,
  code_method    text not null default 'S256',
  expires_at     timestamptz not null,
  used_at        timestamptz
);

-- One table for mobile sessions and MCP tokens; `kind` separates them.
create table access_grants (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references users(id) on delete cascade,
  client_id    text references oauth_clients(id) on delete set null,
  kind         text not null check (kind in ('mobile','mcp')),
  token_hash   text not null unique,
  scopes       text[] not null default '{}',
  label        text,
  issued_at    timestamptz not null default now(),
  expires_at   timestamptz,
  last_used_at timestamptz,
  revoked_at   timestamptz
);
create index access_grants_user_idx on access_grants (user_id, kind) where revoked_at is null;

-- ---------------------------------------------------------- provenance

create table raw_documents (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references users(id) on delete cascade,
  content      text not null,
  content_hash text not null,
  mime         text not null default 'text/plain',
  source_label text,
  imported_at  timestamptz not null default now()
);
create unique index raw_documents_dedupe_uq on raw_documents (user_id, content_hash);

create table origins (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references users(id) on delete cascade,
  kind            text not null check (kind in ('chat','user','expert','document','import','mcp')),
  label           text not null,
  occurred_on     date,
  raw_document_id uuid references raw_documents(id) on delete set null,
  excerpt_start   integer,
  excerpt_end     integer,
  note            text,
  created_at      timestamptz not null default now()
);

create table sources (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references users(id) on delete cascade,
  title      text not null,
  url        text,
  publisher  text,
  summary    text,
  checked_on date,
  status     text not null default 'unverified' check (status in ('active','unverified','outdated')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table evidence_claims (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references users(id) on delete cascade,
  source_id  uuid references sources(id) on delete set null,
  claim_text text not null,
  -- source_backed: manba to'g'ridan-to'g'ri qo'llab-quvvatlaydi
  -- planning_decision: shu foydalanuvchi uchun rejalash qarori
  -- unverified: tekshirilmagan da'vo
  strength   text not null check (strength in ('source_backed','planning_decision','unverified')),
  note       text,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------- user context

create table profile_facts (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references users(id) on delete cascade,
  category      text not null check (category in ('work','equipment','preference','temporary','health','schedule','other')),
  label         text not null,
  value         text not null,
  confidence    text not null check (confidence in ('user_confirmed','ai_inferred')),
  origin_id     uuid references origins(id) on delete set null,
  valid_from    date,
  valid_to      date,
  share_with_ai boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index profile_facts_user_idx on profile_facts (user_id);

create table consents (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references users(id) on delete cascade,
  scope      text not null,
  granted    boolean not null default false,
  updated_at timestamptz not null default now()
);
create unique index consents_user_scope_uq on consents (user_id, scope);

-- --------------------------------------------------------------- plan

create table goals (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null references users(id) on delete cascade,
  title             text not null,
  description       text,
  domain            text not null check (domain in ('exercise','nutrition','sleep','screen','spiritual','other')),
  status            text not null default 'forming' check (status in ('forming','developing','maintaining','paused','finished')),
  priority          integer not null default 3,
  baseline          text,
  outcome_criterion text,
  commitment        text not null default 'flexible' check (commitment in ('fixed','flexible')),
  origin_id         uuid references origins(id) on delete set null,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  archived_at       timestamptz
);

create table plans (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null references users(id) on delete cascade,
  goal_id            uuid references goals(id) on delete set null,
  title              text not null,
  current_version_id uuid,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create table plan_versions (
  id                uuid primary key default gen_random_uuid(),
  plan_id           uuid not null references plans(id) on delete cascade,
  user_id           uuid not null references users(id) on delete cascade,
  version_no        integer not null,
  parent_version_id uuid references plan_versions(id) on delete set null,
  author            text not null check (author in ('user','ai_chat','ai_mcp','import','rollback')),
  reason            text,
  proposal_id       uuid,
  effective_from    date,
  created_at        timestamptz not null default now()
);
create unique index plan_versions_no_uq on plan_versions (plan_id, version_no);
alter table plans add constraint plans_current_version_fk
  foreign key (current_version_id) references plan_versions(id) on delete set null;

create table phases (
  id                   uuid primary key default gen_random_uuid(),
  plan_version_id      uuid not null references plan_versions(id) on delete cascade,
  user_id              uuid not null references users(id) on delete cascade,
  stable_key           text not null,
  ordinal              integer not null default 0,
  title                text not null,
  -- long: 6-12 oy yo'nalish · mid: 1-3 oy bosqich · near: 1-2 hafta tasdiqlangan
  horizon              text not null check (horizon in ('long','mid','near')),
  starts_on            date,
  ends_on              date,
  objective            text,
  transition_criterion text,
  status               text not null default 'draft' check (status in ('draft','confirmed'))
);
create unique index phases_version_key_uq on phases (plan_version_id, stable_key);

create table action_definitions (
  id                uuid primary key default gen_random_uuid(),
  plan_version_id   uuid not null references plan_versions(id) on delete cascade,
  user_id           uuid not null references users(id) on delete cascade,
  phase_id          uuid references phases(id) on delete cascade,
  stable_key        text not null,
  title             text not null,
  domain            text not null check (domain in ('exercise','nutrition','sleep','screen','spiritual','other')),
  purpose           text,
  why_for_you       text,
  why_is_ai_guess   boolean not null default false,
  how_steps         jsonb not null default '[]',
  planned_quantity  jsonb,
  duration_min      integer,
  equipment         text,
  preparation       text,
  constraint_note   text,
  minimal_variant   text,
  tracked_metrics   jsonb not null default '[]',
  schedule_rule     jsonb not null,
  origin_id         uuid references origins(id) on delete set null,
  review_condition  text,
  locked_by_user    boolean not null default false,
  evidence_claim_ids uuid[] not null default '{}',
  created_at        timestamptz not null default now()
);
create unique index action_defs_version_key_uq on action_definitions (plan_version_id, stable_key);

-- Bitta sessiya = bitta qator. Ko'chirish yangi qator yaratmaydi (ikki marta sanalmasligi uchun).
create table scheduled_occurrences (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null references users(id) on delete cascade,
  plan_id           uuid not null references plans(id) on delete cascade,
  plan_version_id   uuid not null references plan_versions(id) on delete cascade,
  action_stable_key text not null,
  occurrence_key    text not null,
  original_date     date not null,
  scheduled_date    date not null,
  scheduled_time    time,
  duration_min      integer,
  status            text not null default 'planned'
                    check (status in ('planned','done','partial','skipped','moved','rest')),
  moved_count       integer not null default 0,
  is_rest           boolean not null default false,
  has_conflict      boolean not null default false,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create unique index occurrences_key_uq on scheduled_occurrences (user_id, occurrence_key);
create index occurrences_date_idx on scheduled_occurrences (user_id, scheduled_date);

create table completion_events (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references users(id) on delete cascade,
  occurrence_id   uuid not null references scheduled_occurrences(id) on delete cascade,
  client_event_id text not null,
  status          text not null check (status in ('done','partial','skipped','rest')),
  actual_payload  jsonb,
  difficulty      integer,
  note            text,
  recorded_at     timestamptz not null,
  device_id       text,
  superseded_by   uuid references completion_events(id) on delete set null,
  created_at      timestamptz not null default now()
);
create unique index completion_events_client_uq on completion_events (user_id, client_event_id);
create index completion_events_occ_idx on completion_events (occurrence_id) where superseded_by is null;

create table measurements (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references users(id) on delete cascade,
  occurrence_id   uuid references scheduled_occurrences(id) on delete set null,
  client_event_id text not null,
  metric          text not null,
  value           numeric not null,
  unit            text not null,
  recorded_at     timestamptz not null,
  source          text not null default 'user' check (source in ('user','session','import')),
  created_at      timestamptz not null default now()
);
create unique index measurements_client_uq on measurements (user_id, client_event_id);

create table sleep_segments (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references users(id) on delete cascade,
  client_event_id text not null,
  start_at        timestamptz not null,
  end_at          timestamptz not null,
  kind            text not null default 'main' check (kind in ('main','nap','post_fajr')),
  attributed_date date not null,
  quality         integer,
  note            text,
  created_at      timestamptz not null default now()
);
create unique index sleep_segments_client_uq on sleep_segments (user_id, client_event_id);

-- ---------------------------------------------------------- knowledge

create table knowledge_cards (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references users(id) on delete cascade,
  title       text not null,
  body        text not null,
  tags        text[] not null default '{}',
  origin_id   uuid references origins(id) on delete set null,
  created_at  timestamptz not null default now(),
  archived_at timestamptz
);

create table knowledge_links (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null references users(id) on delete cascade,
  knowledge_card_id  uuid not null references knowledge_cards(id) on delete cascade,
  plan_id            uuid references plans(id) on delete cascade,
  action_stable_key  text
);

-- ------------------------------------------------------------- import

create table import_sessions (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null references users(id) on delete cascade,
  raw_document_id   uuid not null references raw_documents(id) on delete cascade,
  status            text not null default 'extracting'
                    check (status in ('extracting','review','activated','failed')),
  extraction        jsonb,
  unmapped_segments jsonb not null default '[]',
  decisions         jsonb not null default '{}',
  ai_provider       text,
  ai_model          text,
  error             text,
  plan_id           uuid references plans(id) on delete set null,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  activated_at      timestamptz
);

-- ----------------------------------------------------------- proposals

create table change_proposals (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null references users(id) on delete cascade,
  plan_id             uuid not null references plans(id) on delete cascade,
  base_version_id     uuid not null references plan_versions(id) on delete cascade,
  origin              text not null check (origin in ('ai_chat','mcp','import','user')),
  origin_client       text,
  title               text not null,
  summary             text not null,
  rationale           text,
  assumptions         text[] not null default '{}',
  evidence_claim_ids  uuid[] not null default '{}',
  source_ids          uuid[] not null default '{}',
  scope               text not null default 'future_occurrences'
                      check (scope in ('today','future_occurrences','phase_rule')),
  effective_from      date,
  ops                 jsonb not null,
  status              text not null default 'pending'
                      check (status in ('pending','accepted','rejected','stale','superseded')),
  decline_reason      text,
  decline_persistence text check (decline_persistence in ('once','never_again')),
  unverified_claims   jsonb not null default '[]',
  resulting_version_id uuid references plan_versions(id) on delete set null,
  created_at          timestamptz not null default now(),
  decided_at          timestamptz
);
create index change_proposals_plan_idx on change_proposals (plan_id, status);

create table proposal_preferences (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references users(id) on delete cascade,
  pattern_key text not null,
  reason      text,
  created_at  timestamptz not null default now()
);
create unique index proposal_prefs_uq on proposal_preferences (user_id, pattern_key);

-- ------------------------------------------------------------- prayer

create table prayer_schedules (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references users(id) on delete cascade,
  source_id  uuid references sources(id) on delete set null,
  city       text not null,
  method     text,
  timezone   text not null default 'Asia/Tashkent',
  created_at timestamptz not null default now()
);

-- Har sana alohida qator; bitta kun butun yilga takrorlanmaydi.
create table prayer_times (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references users(id) on delete cascade,
  schedule_id uuid not null references prayer_schedules(id) on delete cascade,
  on_date     date not null,
  fajr time, sunrise time, dhuhr time, asr time, maghrib time, isha time,
  entered_by  text not null default 'import' check (entered_by in ('import','user')),
  created_at  timestamptz not null default now()
);
create unique index prayer_times_uq on prayer_times (user_id, on_date);

-- ------------------------------------------------------ ops & reviews

create table reminder_settings (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references users(id) on delete cascade,
  channel    text not null check (channel in ('daily_action','session','weekly_review')),
  enabled    boolean not null default true,
  quiet_from time,
  quiet_to   time,
  lead_min   integer not null default 10,
  updated_at timestamptz not null default now()
);
create unique index reminder_settings_uq on reminder_settings (user_id, channel);

create table weekly_reviews (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references users(id) on delete cascade,
  plan_id     uuid references plans(id) on delete cascade,
  period_from date not null,
  period_to   date not null,
  stats       jsonb not null,
  narrative   text,
  ai_provider text,
  ai_model    text,
  created_at  timestamptz not null default now()
);
create unique index weekly_reviews_uq on weekly_reviews (user_id, plan_id, period_from);

create table ai_usage (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references users(id) on delete cascade,
  on_date       date not null,
  kind          text not null,
  request_count integer not null default 0,
  tokens_in     integer not null default 0,
  tokens_out    integer not null default 0
);
create unique index ai_usage_uq on ai_usage (user_id, on_date, kind);

create table chat_messages (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references users(id) on delete cascade,
  role        text not null check (role in ('user','assistant','system')),
  content     text not null,
  proposal_id uuid references change_proposals(id) on delete set null,
  meta        jsonb not null default '{}',
  created_at  timestamptz not null default now()
);
create index chat_messages_user_idx on chat_messages (user_id, created_at);

create table sync_state (
  user_id            uuid primary key references users(id) on delete cascade,
  last_push_at       timestamptz,
  last_pull_at       timestamptz,
  server_data_as_of  timestamptz not null default now()
);

create table audit_log (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid references users(id) on delete cascade,
  actor      text not null check (actor in ('user','ai_chat','mcp','system')),
  action     text not null,
  entity     text,
  entity_id  text,
  detail     jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index audit_log_user_idx on audit_log (user_id, created_at desc);
