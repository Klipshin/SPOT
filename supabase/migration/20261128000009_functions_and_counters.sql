-- =============================================================================
-- SPOT · 0009 · Counter sync triggers and the RPCs the app calls
-- =============================================================================
-- communities.member_count/active_members and posts.upvotes/downvotes are
-- caches. Triggers recount them from the source tables on every change, so
-- they are always correct. The RPCs the API routes call also just recount:
-- calling one twice, or calling the "wrong" one (vote/route.ts calls
-- increment_* when a vote is removed), cannot push a counter out of sync.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Community member counts
-- -----------------------------------------------------------------------------
create or replace function public.refresh_community_member_counts(p_community_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.communities c
  set member_count   = (select count(*) from public.community_members m
                        where m.community_id = p_community_id),
      active_members = (select count(*) from public.community_members m
                        where m.community_id = p_community_id and m.is_active)
  where c.community_id = p_community_id;
$$;

create or replace function public.community_members_sync_counts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op in ('INSERT', 'UPDATE') then
    perform public.refresh_community_member_counts(new.community_id);
  end if;
  if tg_op = 'DELETE'
     or (tg_op = 'UPDATE' and old.community_id is distinct from new.community_id) then
    perform public.refresh_community_member_counts(old.community_id);
  end if;
  return null;
end;
$$;

drop trigger if exists community_members_sync_counts on public.community_members;
create trigger community_members_sync_counts
  after insert or delete or update of community_id, is_active on public.community_members
  for each row execute function public.community_members_sync_counts();

-- RPC: increment_member_count
-- Call sites use two parameter names:
--   /api/communities/join        -> { community_id_param }
--   /api/communities/[id]/join   -> { p_community_id }
-- Both are accepted.
create or replace function public.increment_member_count(
  p_community_id     uuid default null,
  community_id_param uuid default null
)
returns void
language sql
security definer
set search_path = ''
as $$
  select public.refresh_community_member_counts(coalesce(p_community_id, community_id_param));
$$;

-- RPC: decrement_member_count, from /api/communities/[id]/leave -> { p_community_id }
create or replace function public.decrement_member_count(p_community_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  select public.refresh_community_member_counts(p_community_id);
$$;

-- -----------------------------------------------------------------------------
-- Post vote counts
-- -----------------------------------------------------------------------------
create or replace function public.refresh_post_vote_counts(p_post_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.posts p
  set upvotes   = (select count(*) from public.votes v
                   where v.post_id = p_post_id and v.vote_type = 'upvote'),
      downvotes = (select count(*) from public.votes v
                   where v.post_id = p_post_id and v.vote_type = 'downvote')
  where p.post_id = p_post_id;
$$;

create or replace function public.votes_sync_counts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op in ('INSERT', 'UPDATE') and new.post_id is not null then
    perform public.refresh_post_vote_counts(new.post_id);
  end if;
  if old.post_id is not null
     and (tg_op = 'DELETE' or (tg_op = 'UPDATE' and old.post_id is distinct from new.post_id)) then
    perform public.refresh_post_vote_counts(old.post_id);
  end if;
  return null;
end;
$$;

drop trigger if exists votes_sync_counts on public.votes;
create trigger votes_sync_counts
  after insert or delete or update of post_id, vote_type on public.votes
  for each row execute function public.votes_sync_counts();

-- RPCs called by /api/posts/[id]/vote with { p_post_id }.
create or replace function public.increment_post_upvotes(p_post_id uuid)
returns void language sql security definer set search_path = '' as $$
  select public.refresh_post_vote_counts(p_post_id);
$$;

create or replace function public.decrement_post_upvotes(p_post_id uuid)
returns void language sql security definer set search_path = '' as $$
  select public.refresh_post_vote_counts(p_post_id);
$$;

create or replace function public.increment_post_downvotes(p_post_id uuid)
returns void language sql security definer set search_path = '' as $$
  select public.refresh_post_vote_counts(p_post_id);
$$;

create or replace function public.decrement_post_downvotes(p_post_id uuid)
returns void language sql security definer set search_path = '' as $$
  select public.refresh_post_vote_counts(p_post_id);
$$;

-- -----------------------------------------------------------------------------
-- Function privileges. Anonymous visitors can call none of these.
-- -----------------------------------------------------------------------------
revoke execute on function public.refresh_community_member_counts(uuid) from public, anon, authenticated;
revoke execute on function public.refresh_post_vote_counts(uuid)        from public, anon, authenticated;

revoke execute on function public.increment_member_count(uuid, uuid) from public, anon;
revoke execute on function public.decrement_member_count(uuid)       from public, anon;
revoke execute on function public.increment_post_upvotes(uuid)       from public, anon;
revoke execute on function public.decrement_post_upvotes(uuid)       from public, anon;
revoke execute on function public.increment_post_downvotes(uuid)     from public, anon;
revoke execute on function public.decrement_post_downvotes(uuid)     from public, anon;

grant execute on function public.increment_member_count(uuid, uuid) to authenticated, service_role;
grant execute on function public.decrement_member_count(uuid)       to authenticated, service_role;
grant execute on function public.increment_post_upvotes(uuid)       to authenticated, service_role;
grant execute on function public.decrement_post_upvotes(uuid)       to authenticated, service_role;
grant execute on function public.increment_post_downvotes(uuid)     to authenticated, service_role;
grant execute on function public.decrement_post_downvotes(uuid)     to authenticated, service_role;
