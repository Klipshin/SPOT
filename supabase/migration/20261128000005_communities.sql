-- =============================================================================
-- SPOT · 0005 · communities, community_members, flairs
-- =============================================================================
-- community_members.community_role is a boolean: true = moderator (the creator),
-- false = regular member. The API turns it into 'moderator' or 'member'.
-- =============================================================================

create table if not exists public.communities (
  community_id    uuid primary key default gen_random_uuid(),
  created_by      uuid references public.user_profiles (user_id) on delete set null,
  community_name  text not null,
  location        text,
  banner_image    text,   -- path in the community-images bucket, or a full URL (never base64, see 0012)
  profile_picture text,   -- path in the community-images bucket, or a full URL (never base64, see 0012)
  member_count    integer not null default 0,   -- kept in sync by a trigger (0009)
  active_members  integer not null default 0,   -- kept in sync by a trigger (0009)
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists communities_name_idx         on public.communities (community_name);
create index if not exists communities_member_count_idx on public.communities (member_count desc);

drop trigger if exists communities_set_updated_at on public.communities;
create trigger communities_set_updated_at
  before update of community_name, location, banner_image, profile_picture on public.communities
  for each row execute function public.set_updated_at();

create table if not exists public.community_members (
  member_id      uuid primary key default gen_random_uuid(),
  community_id   uuid not null references public.communities (community_id) on delete cascade,
  user_id        uuid not null references public.user_profiles (user_id) on delete cascade,
  community_role boolean not null default false,   -- true = moderator
  is_active      boolean not null default true,
  joined_at      timestamptz not null default now()
);

-- One membership per user per community. This is a unique INDEX rather than a
-- constraint so PostgREST does not treat this table as a many-to-many link
-- between communities and user_profiles. That would make embeds ambiguous.
create unique index if not exists community_members_community_user_key
  on public.community_members (community_id, user_id);
create index if not exists community_members_user_id_idx on public.community_members (user_id);

-- Flairs are tags scoped to a community. POST /api/communities/[id]/posts/create
-- creates them when they are first used, then links them to posts through
-- post_flairs (0006).
create table if not exists public.flairs (
  flair_id     uuid primary key default gen_random_uuid(),
  community_id uuid references public.communities (community_id) on delete cascade,
  name         text not null,
  created_at   timestamptz not null default now()
);

create unique index if not exists flairs_community_name_key on public.flairs (community_id, name);
create index if not exists flairs_name_idx on public.flairs (name);
