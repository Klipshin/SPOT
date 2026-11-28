-- =============================================================================
-- SPOT · 0010 · Row Level Security
-- =============================================================================
-- The app reaches data two ways:
--   • API routes (src/app/api/**) use the service_role key, which bypasses RLS.
--     They do their own auth checks.
--   • Browser code (services.ts, hooks, pages, NotificationBell, AI_chat,
--     admin pages) uses the anon key plus the user's session. RLS applies.
-- These policies allow exactly what the browser code does today and nothing
-- else. If you move a browser query into an API route, you can tighten the
-- matching policy.
-- =============================================================================

-- Moderator check that cannot recurse into community_members RLS.
create or replace function public.is_community_moderator(p_community_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_members m
    where m.community_id = p_community_id
      and m.user_id = (select auth.uid())
      and m.community_role = true
  );
$$;

-- Enable RLS on every app table.
alter table public.user_profiles      enable row level security;
alter table public.experts            enable row level security;
alter table public.species            enable row level security;
alter table public.safety_protocols   enable row level security;
alter table public.identifications    enable row level security;
alter table public.expert_validations enable row level security;
alter table public.communities        enable row level security;
alter table public.community_members  enable row level security;
alter table public.flairs             enable row level security;
alter table public.posts              enable row level security;
alter table public.post_flairs        enable row level security;
alter table public.comments           enable row level security;
alter table public.votes              enable row level security;
alter table public.reports            enable row level security;
alter table public.moderation_logs    enable row level security;
alter table public.chat_history       enable row level security;

-- -----------------------------------------------------------------------------
-- user_profiles
-- Any signed-in user can read profiles (usernames and avatars appear
-- everywhere). Users write their own row. Admins can update anyone
-- (suspend/activate, reject an expert).
-- -----------------------------------------------------------------------------
drop policy if exists "user_profiles: read"          on public.user_profiles;
drop policy if exists "user_profiles: insert own"    on public.user_profiles;
drop policy if exists "user_profiles: update own"    on public.user_profiles;
drop policy if exists "user_profiles: admin delete"  on public.user_profiles;

create policy "user_profiles: read" on public.user_profiles
  for select to authenticated using (true);

create policy "user_profiles: insert own" on public.user_profiles
  for insert to authenticated with check (user_id = (select auth.uid()));

create policy "user_profiles: update own" on public.user_profiles
  for update to authenticated
  using      (user_id = (select auth.uid()) or public.is_admin())
  with check (user_id = (select auth.uid()) or public.is_admin());

create policy "user_profiles: admin delete" on public.user_profiles
  for delete to authenticated using (public.is_admin());

-- -----------------------------------------------------------------------------
-- experts. The verification documents are private: only the applicant and
-- admins can read them. API routes read is_verified with service_role.
-- -----------------------------------------------------------------------------
drop policy if exists "experts: read own or admin"   on public.experts;
drop policy if exists "experts: insert own"          on public.experts;
drop policy if exists "experts: update own or admin" on public.experts;
drop policy if exists "experts: admin delete"        on public.experts;

create policy "experts: read own or admin" on public.experts
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

create policy "experts: insert own" on public.experts
  for insert to authenticated with check (user_id = (select auth.uid()));

create policy "experts: update own or admin" on public.experts
  for update to authenticated
  using      (user_id = (select auth.uid()) or public.is_admin())
  with check (user_id = (select auth.uid()) or public.is_admin());

create policy "experts: admin delete" on public.experts
  for delete to authenticated using (public.is_admin());

-- -----------------------------------------------------------------------------
-- Species catalogue: signed-in users read. Writes go through service_role only.
-- -----------------------------------------------------------------------------
drop policy if exists "species: read"            on public.species;
drop policy if exists "safety_protocols: read"   on public.safety_protocols;
drop policy if exists "identifications: read"    on public.identifications;
drop policy if exists "expert_validations: read" on public.expert_validations;
drop policy if exists "flairs: read"             on public.flairs;

create policy "species: read"            on public.species            for select to authenticated using (true);
create policy "safety_protocols: read"   on public.safety_protocols   for select to authenticated using (true);
create policy "identifications: read"    on public.identifications    for select to authenticated using (true);
create policy "expert_validations: read" on public.expert_validations for select to authenticated using (true);
create policy "flairs: read"             on public.flairs             for select to authenticated using (true);

-- -----------------------------------------------------------------------------
-- communities
-- -----------------------------------------------------------------------------
drop policy if exists "communities: read"                on public.communities;
drop policy if exists "communities: create as self"      on public.communities;
drop policy if exists "communities: moderator update"    on public.communities;
drop policy if exists "communities: moderator delete"    on public.communities;

create policy "communities: read" on public.communities
  for select to authenticated using (true);

create policy "communities: create as self" on public.communities
  for insert to authenticated with check (created_by = (select auth.uid()));

create policy "communities: moderator update" on public.communities
  for update to authenticated
  using      (public.is_community_moderator(community_id) or public.is_admin())
  with check (public.is_community_moderator(community_id) or public.is_admin());

-- services.ts deletes the community it just created if adding the creator as
-- a member fails, so the creator may delete too.
create policy "communities: moderator delete" on public.communities
  for delete to authenticated
  using (public.is_community_moderator(community_id)
         or created_by = (select auth.uid())
         or public.is_admin());

-- -----------------------------------------------------------------------------
-- community_members
-- A user may add only themselves. They may join as moderator only in a
-- community they created.
-- -----------------------------------------------------------------------------
drop policy if exists "community_members: read"               on public.community_members;
drop policy if exists "community_members: join as self"       on public.community_members;
drop policy if exists "community_members: moderator update"   on public.community_members;
drop policy if exists "community_members: leave or moderate"  on public.community_members;

create policy "community_members: read" on public.community_members
  for select to authenticated using (true);

create policy "community_members: join as self" on public.community_members
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and (
      community_role = false
      or exists (
        select 1 from public.communities c
        where c.community_id = community_members.community_id
          and c.created_by = (select auth.uid())
      )
    )
  );

create policy "community_members: moderator update" on public.community_members
  for update to authenticated
  using      (public.is_community_moderator(community_id) or public.is_admin())
  with check (public.is_community_moderator(community_id) or public.is_admin());

create policy "community_members: leave or moderate" on public.community_members
  for delete to authenticated
  using (user_id = (select auth.uid())
         or public.is_community_moderator(community_id)
         or public.is_admin());

-- -----------------------------------------------------------------------------
-- posts
-- -----------------------------------------------------------------------------
drop policy if exists "posts: read"                 on public.posts;
drop policy if exists "posts: create own"           on public.posts;
drop policy if exists "posts: update own"           on public.posts;
drop policy if exists "posts: delete own or moderate" on public.posts;

create policy "posts: read" on public.posts
  for select to authenticated using (true);

create policy "posts: create own" on public.posts
  for insert to authenticated with check (user_id = (select auth.uid()));

create policy "posts: update own" on public.posts
  for update to authenticated
  using      (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "posts: delete own or moderate" on public.posts
  for delete to authenticated
  using (user_id = (select auth.uid())
         or public.is_community_moderator(community_id)
         or public.is_admin());

-- -----------------------------------------------------------------------------
-- post_flairs
-- -----------------------------------------------------------------------------
drop policy if exists "post_flairs: read"              on public.post_flairs;
drop policy if exists "post_flairs: tag own posts"     on public.post_flairs;
drop policy if exists "post_flairs: untag own posts"   on public.post_flairs;

create policy "post_flairs: read" on public.post_flairs
  for select to authenticated using (true);

create policy "post_flairs: tag own posts" on public.post_flairs
  for insert to authenticated
  with check (exists (select 1 from public.posts p
                      where p.post_id = post_flairs.post_id
                        and p.user_id = (select auth.uid())));

create policy "post_flairs: untag own posts" on public.post_flairs
  for delete to authenticated
  using (exists (select 1 from public.posts p
                 where p.post_id = post_flairs.post_id
                   and p.user_id = (select auth.uid())));

-- -----------------------------------------------------------------------------
-- comments
-- -----------------------------------------------------------------------------
drop policy if exists "comments: read"                   on public.comments;
drop policy if exists "comments: create own"             on public.comments;
drop policy if exists "comments: update own"             on public.comments;
drop policy if exists "comments: delete own or moderate" on public.comments;

create policy "comments: read" on public.comments
  for select to authenticated using (true);

create policy "comments: create own" on public.comments
  for insert to authenticated with check (user_id = (select auth.uid()));

create policy "comments: update own" on public.comments
  for update to authenticated
  using      (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "comments: delete own or moderate" on public.comments
  for delete to authenticated
  using (
    user_id = (select auth.uid())
    or public.is_admin()
    or exists (select 1 from public.posts p
               where p.post_id = comments.post_id
                 and public.is_community_moderator(p.community_id))
  );

-- -----------------------------------------------------------------------------
-- votes. Readable by everyone signed in: NotificationBell reads votes on
-- your posts, and services.ts counts them.
-- -----------------------------------------------------------------------------
drop policy if exists "votes: read"       on public.votes;
drop policy if exists "votes: cast own"   on public.votes;
drop policy if exists "votes: change own" on public.votes;
drop policy if exists "votes: remove own" on public.votes;

create policy "votes: read" on public.votes
  for select to authenticated using (true);

create policy "votes: cast own" on public.votes
  for insert to authenticated with check (user_id = (select auth.uid()));

create policy "votes: change own" on public.votes
  for update to authenticated
  using      (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "votes: remove own" on public.votes
  for delete to authenticated using (user_id = (select auth.uid()));

-- -----------------------------------------------------------------------------
-- reports. Users file them. Admins read and dismiss them.
-- -----------------------------------------------------------------------------
drop policy if exists "reports: file own"           on public.reports;
drop policy if exists "reports: read own or admin"  on public.reports;
drop policy if exists "reports: admin update"       on public.reports;
drop policy if exists "reports: admin delete"       on public.reports;

create policy "reports: file own" on public.reports
  for insert to authenticated with check (reporter_user_id = (select auth.uid()));

create policy "reports: read own or admin" on public.reports
  for select to authenticated
  using (reporter_user_id = (select auth.uid()) or public.is_admin());

create policy "reports: admin update" on public.reports
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "reports: admin delete" on public.reports
  for delete to authenticated using (public.is_admin());

-- -----------------------------------------------------------------------------
-- moderation_logs
-- -----------------------------------------------------------------------------
drop policy if exists "moderation_logs: moderators read"   on public.moderation_logs;
drop policy if exists "moderation_logs: moderators insert" on public.moderation_logs;

create policy "moderation_logs: moderators read" on public.moderation_logs
  for select to authenticated
  using (public.is_community_moderator(community_id) or public.is_admin());

create policy "moderation_logs: moderators insert" on public.moderation_logs
  for insert to authenticated
  with check (moderator_id = (select auth.uid())
              and public.is_community_moderator(community_id));

-- -----------------------------------------------------------------------------
-- chat_history: private to each user.
-- -----------------------------------------------------------------------------
drop policy if exists "chat_history: own rows" on public.chat_history;

create policy "chat_history: own rows" on public.chat_history
  for all to authenticated
  using      (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
