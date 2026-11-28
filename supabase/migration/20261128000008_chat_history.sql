-- =============================================================================
-- SPOT · 0008 · chat_history (AI identification chat, src/app/AI_chat)
-- =============================================================================
-- The browser reads and writes this table directly. RLS limits each user to
-- their own rows.
-- =============================================================================

create table if not exists public.chat_history (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  session_id  text,                 -- groups messages into a conversation (not written by the app yet)
  role        text not null check (role in ('user', 'assistant')),
  content     text,
  image_url   text,                 -- public URL from the chat-images bucket
  predictions jsonb,                -- array of species predictions from /api/identify
  created_at  timestamptz not null default now()
);

create index if not exists chat_history_user_created_idx on public.chat_history (user_id, created_at desc);
create index if not exists chat_history_session_id_idx   on public.chat_history (session_id);
