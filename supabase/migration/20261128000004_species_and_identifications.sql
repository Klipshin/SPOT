-- =============================================================================
-- SPOT · 0004 · species, safety_protocols, identifications, expert_validations
-- =============================================================================
-- Flow:
--   1. Each post gets an identification (placeholder species, confidence 0).
--   2. An expert verifies the post (POST /api/posts/[id]/verify). That creates
--      a species row and an optional safety_protocols row, points the
--      identification at the new species, and inserts an expert_validations row.
--   3. A post counts as "verified" when its identification has at least one
--      expert_validations row.
-- Every write goes through service_role API routes. Browsers only read.
-- =============================================================================

create table if not exists public.species (
  species_id          uuid primary key default gen_random_uuid(),
  scientific_name     text,
  common_name         text,
  habitat             text,
  conservation_status text not null default 'Unknown',
  behavior            text,
  image_url           text,
  created_at          timestamptz not null default now()
);

create index if not exists species_scientific_name_idx on public.species (scientific_name);

create table if not exists public.safety_protocols (
  protocol_id  uuid primary key default gen_random_uuid(),
  species_id   uuid not null references public.species (species_id) on delete cascade,
  guidance     text,
  safety_level text,
  created_at   timestamptz not null default now()
);

create index if not exists safety_protocols_species_id_idx on public.safety_protocols (species_id);

create table if not exists public.identifications (
  identification_id uuid primary key default gen_random_uuid(),
  -- Both columns are nullable: verify/route.ts can create an identification
  -- with neither a user nor a species.
  user_id           uuid references public.user_profiles (user_id) on delete set null,
  species_id        uuid references public.species (species_id) on delete set null,
  image_url         text,
  confidence_score  double precision,
  identified_at     timestamptz not null default now()
);

create index if not exists identifications_user_id_idx    on public.identifications (user_id);
create index if not exists identifications_species_id_idx on public.identifications (species_id);

create table if not exists public.expert_validations (
  validation_id     uuid primary key default gen_random_uuid(),
  identification_id uuid not null references public.identifications (identification_id) on delete cascade,
  expert_id         uuid not null references public.experts (expert_id) on delete cascade,
  validation_status text default 'pending',   -- the app writes 'verified'
  validation_notes  text,
  validated_at      timestamptz not null default now()
);

create index if not exists expert_validations_identification_id_idx on public.expert_validations (identification_id);
create index if not exists expert_validations_expert_id_idx         on public.expert_validations (expert_id);
