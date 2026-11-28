-- =============================================================================
-- SPOT · 0007 · reports (user reports) and moderation_logs (moderator actions)
-- =============================================================================

-- content_id points at a post or a comment, depending on `type`. Because it
-- can point at either table, it has no foreign key.
create table if not exists public.reports (
  id               uuid primary key default gen_random_uuid(),
  reporter_user_id uuid references public.user_profiles (user_id) on delete set null,
  reported_user_id uuid references public.user_profiles (user_id) on delete cascade,
  content_id       uuid not null,
  type             text not null check (type in ('post', 'comment')),
  violation        text not null,   -- one of src/lib/data/contentViolations.ts
  is_dismissed     boolean not null default false,
  reported_at      timestamptz not null default now()
);

create index if not exists reports_is_dismissed_idx on public.reports (is_dismissed, reported_at desc);
create index if not exists reports_content_id_idx   on public.reports (content_id);

-- Written by DELETE /api/posts/[id]/delete when a moderator removes a post
-- they did not author.
create table if not exists public.moderation_logs (
  log_id         uuid primary key default gen_random_uuid(),
  community_id   uuid not null references public.communities (community_id) on delete cascade,
  moderator_id   uuid not null references public.user_profiles (user_id) on delete cascade,
  action         text not null,   -- 'delete_post', 'ban_user', 'remove_comment', ...
  target_post_id uuid references public.posts (post_id) on delete set null,
  target_user_id uuid references public.user_profiles (user_id) on delete set null,
  reason         text,
  created_at     timestamptz not null default now()
);

create index if not exists moderation_logs_community_idx  on public.moderation_logs (community_id);
create index if not exists moderation_logs_moderator_idx  on public.moderation_logs (moderator_id);
create index if not exists moderation_logs_created_at_idx on public.moderation_logs (created_at desc);
