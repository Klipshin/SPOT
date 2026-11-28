-- =============================================================================
-- SPOT · 0003 · experts (expert verification applications)
-- =============================================================================
-- One row per user who applied as an expert. Admins approve the row
-- (is_verified = true) or reject it (the row is deleted and
-- user_profiles.is_expert is set back to false).
-- The document columns hold paths inside the expert-files bucket.
-- =============================================================================

create table if not exists public.experts (
  expert_id        uuid primary key default gen_random_uuid(),
  -- The FK to user_profiles is required: verification/route.ts embeds
  -- `experts ( user_profiles:user_id (...) )`.
  user_id          uuid not null unique references public.user_profiles (user_id) on delete cascade,
  occupation       text,
  id_docu          text,
  employment_proof text,
  diploma_docu     text,
  academic_profile text,
  is_verified      boolean not null default false,
  verified_at      timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index if not exists experts_is_verified_idx on public.experts (is_verified);

drop trigger if exists experts_set_updated_at on public.experts;
create trigger experts_set_updated_at
  before update on public.experts
  for each row execute function public.set_updated_at();

-- Guard: applicants can create and edit their own row (occupation, documents)
-- but can never verify themselves.
create or replace function public.experts_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.is_privileged() then
    if tg_op = 'INSERT' then
      new.is_verified := false;
      new.verified_at := null;
    else
      new.is_verified := old.is_verified;
      new.verified_at := old.verified_at;
      new.user_id     := old.user_id;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists experts_guard on public.experts;
create trigger experts_guard
  before insert or update on public.experts
  for each row execute function public.experts_guard();
