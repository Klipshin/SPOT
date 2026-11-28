-- =============================================================================
-- SPOT · 0006 · posts, post_flairs, comments, votes
-- =============================================================================
-- Do not rename the constraints below. The app uses these exact names as
-- PostgREST embed hints:
--   posts_user_id_fkey, posts_community_id_fkey,
--   comments_user_id_fkey, votes_user_id_fkey
-- =============================================================================

create table if not exists public.posts (
  post_id           uuid primary key default gen_random_uuid(),
  user_id           uuid not null,
  community_id      uuid not null,
  identification_id uuid,
  flair_id          uuid,             -- legacy single flair; post_flairs is what the app uses
  title             text not null,
  content           text not null,
  media_url         text,             -- path in post-media, or a full URL (never base64, see 0012)
  location          text,             -- human-readable place name
  latitude          double precision,
  longitude         double precision,
  upvotes           integer not null default 0,   -- kept in sync by a trigger (0009)
  downvotes         integer not null default 0,   -- kept in sync by a trigger (0009)
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint posts_user_id_fkey
    foreign key (user_id) references public.user_profiles (user_id) on delete cascade,
  constraint posts_community_id_fkey
    foreign key (community_id) references public.communities (community_id) on delete cascade,
  constraint posts_identification_id_fkey
    foreign key (identification_id) references public.identifications (identification_id) on delete set null,
  constraint posts_flair_id_fkey
    foreign key (flair_id) references public.flairs (flair_id) on delete set null
);

create index if not exists posts_created_at_idx        on public.posts (created_at desc);
create index if not exists posts_user_id_idx           on public.posts (user_id);
create index if not exists posts_community_id_idx      on public.posts (community_id, created_at desc);
create index if not exists posts_identification_id_idx on public.posts (identification_id);
create index if not exists posts_location_idx          on public.posts (location);
create index if not exists posts_coordinates_idx       on public.posts (latitude, longitude);

comment on column public.posts.location  is 'Human-readable location name/address';
comment on column public.posts.latitude  is 'Latitude coordinate for map pinning';
comment on column public.posts.longitude is 'Longitude coordinate for map pinning';

-- Only content edits change updated_at. Vote-counter updates do not.
drop trigger if exists posts_set_updated_at on public.posts;
create trigger posts_set_updated_at
  before update of title, content, media_url, location, latitude, longitude on public.posts
  for each row execute function public.set_updated_at();

-- Links posts to flairs, many to many.
create table if not exists public.post_flairs (
  post_id    uuid not null references public.posts (post_id) on delete cascade,
  flair_id   uuid not null references public.flairs (flair_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, flair_id)
);

create index if not exists post_flairs_flair_id_idx on public.post_flairs (flair_id);

create table if not exists public.comments (
  comment_id        uuid primary key default gen_random_uuid(),
  post_id           uuid not null references public.posts (post_id) on delete cascade,
  user_id           uuid not null,
  parent_comment_id uuid references public.comments (comment_id) on delete cascade,
  content           text not null,
  media_url         text,             -- path in comment-media, or a full URL (never base64, see 0012)
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint comments_user_id_fkey
    foreign key (user_id) references public.user_profiles (user_id) on delete cascade
);

create index if not exists comments_post_id_idx           on public.comments (post_id, created_at);
create index if not exists comments_user_id_idx           on public.comments (user_id);
create index if not exists comments_parent_comment_id_idx on public.comments (parent_comment_id);

drop trigger if exists comments_set_updated_at on public.comments;
create trigger comments_set_updated_at
  before update on public.comments
  for each row execute function public.set_updated_at();

-- A vote is on exactly one post OR exactly one comment.
create table if not exists public.votes (
  vote_id    uuid primary key default gen_random_uuid(),
  user_id    uuid not null,
  post_id    uuid references public.posts (post_id) on delete cascade,
  comment_id uuid references public.comments (comment_id) on delete cascade,
  vote_type  text not null check (vote_type in ('upvote', 'downvote')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint votes_user_id_fkey
    foreign key (user_id) references public.user_profiles (user_id) on delete cascade,
  constraint votes_target_check check (num_nonnulls(post_id, comment_id) = 1)
);

-- voteService.castVote upserts with onConflict 'user_id,post_id', so this
-- unique index must stay non-partial. Like community_members, these are
-- indexes rather than constraints so PostgREST embeds stay unambiguous.
create unique index if not exists votes_user_post_key    on public.votes (user_id, post_id);
create unique index if not exists votes_user_comment_key on public.votes (user_id, comment_id);
create index if not exists votes_post_id_idx    on public.votes (post_id, vote_type);
create index if not exists votes_comment_id_idx on public.votes (comment_id);

drop trigger if exists votes_set_updated_at on public.votes;
create trigger votes_set_updated_at
  before update on public.votes
  for each row execute function public.set_updated_at();
