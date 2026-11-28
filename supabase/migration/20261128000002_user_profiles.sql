-- =============================================================================
-- SPOT · 0002 · user_profiles (one row per auth user)
-- =============================================================================
-- A trigger on auth.users creates the row at signup. The app depends on this:
--   • /auth/callback UPDATEs is_expert straight after OAuth signup.
--   • initial-setup UPSERTs username/name/picture/location onto the row.
--   • a row whose username is NULL sends the user to /initial-setup.
-- =============================================================================

create table if not exists public.user_profiles (
  user_id            uuid primary key references auth.users (id) on delete cascade,
  -- Read-only alias of user_id. src/app/settings/page.tsx filters on `id`.
  -- Drop this column once that page uses user_id.
  id                 uuid generated always as (user_id) stored,
  username           text,
  name               text,
  profile_picture    text,          -- path inside the profile-pictures bucket, or a full URL
  location           text,
  bio                text,
  occupation         text,
  is_expert          boolean not null default false,
  is_suspended       boolean not null default false,
  profile_visibility text    not null default 'public',
  show_email         boolean not null default true,
  show_location      boolean not null default true,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

-- Usernames are unique regardless of case. Empty strings are left out because
-- the app sometimes writes '' while a profile is half set up.
create unique index if not exists user_profiles_username_lower_key
  on public.user_profiles (lower(username))
  where username is not null and username <> '';

create index if not exists user_profiles_is_suspended_idx on public.user_profiles (is_suspended);
create index if not exists user_profiles_created_at_idx   on public.user_profiles (created_at);

drop trigger if exists user_profiles_set_updated_at on public.user_profiles;
create trigger user_profiles_set_updated_at
  before update on public.user_profiles
  for each row execute function public.set_updated_at();

-- -----------------------------------------------------------------------------
-- Guard: users can edit their own profile from the browser, but only admins
-- and service_role can change is_suspended.
-- -----------------------------------------------------------------------------
create or replace function public.user_profiles_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.is_privileged() then
    if tg_op = 'INSERT' then
      new.is_suspended := false;
    else
      new.is_suspended := old.is_suspended;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists user_profiles_guard on public.user_profiles;
create trigger user_profiles_guard
  before insert or update on public.user_profiles
  for each row execute function public.user_profiles_guard();

-- -----------------------------------------------------------------------------
-- Create a profile for every new auth user.
-- Email signup passes options.data.is_expert ('true'/'false') and role.
-- -----------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_profiles (user_id, is_expert, name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'is_expert', 'false') = 'true'
      or coalesce(new.raw_user_meta_data ->> 'role', '') = 'expert',
    coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name')
  )
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill: give a profile to any auth user that existed before this migration.
insert into public.user_profiles (user_id)
select u.id from auth.users u
on conflict (user_id) do nothing;
