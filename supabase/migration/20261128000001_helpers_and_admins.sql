-- =============================================================================
-- SPOT · 0001 · Shared helpers and app admins
-- =============================================================================
-- Run order: this file first. Every later migration depends on these helpers.
-- Safe to re-run.
-- =============================================================================

-- Keeps updated_at current on UPDATE.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- app_admins
-- The Next.js app decides who is an admin from ADMIN_EMAILS in .env
-- (middleware + login). The admin pages then read and write data straight from
-- the browser, so the database also has to know who the admins are. This table
-- holds that list for Row Level Security. Keep it the same as ADMIN_EMAILS.
-- See supabase/seed.sql.
-- -----------------------------------------------------------------------------
create table if not exists public.app_admins (
  email      text primary key check (email = lower(email)),
  created_at timestamptz not null default now()
);

alter table public.app_admins enable row level security;
-- No policies on purpose: only service_role and the SECURITY DEFINER
-- functions below can read it.

-- True when the caller's JWT email is listed in app_admins.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.app_admins a
    where a.email = lower(coalesce((select auth.jwt()) ->> 'email', ''))
  );
$$;

-- True for service_role (API routes that use the admin client), for the SQL
-- editor or migrations (no JWT at all), and for app admins.
-- Guard triggers use it to protect columns that end users must not change.
create or replace function public.is_privileged()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select auth.jwt()) ->> 'role', 'postgres') not in ('anon', 'authenticated')
         or public.is_admin();
$$;
