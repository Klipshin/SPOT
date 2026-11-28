-- =============================================================================
-- SPOT · seed.sql
-- =============================================================================
-- Run this after every migration in supabase/migration/ has been applied.
-- Safe to re-run.
-- =============================================================================

-- 1. Admins. Use the same addresses as ADMIN_EMAILS in .env, in lowercase.
--    The app lets these users into /admin. This table lets them read and
--    change admin data through RLS.
insert into public.app_admins (email) values
  ('admin@example.com')            -- <- replace with your admin email(s)
on conflict (email) do nothing;

-- 2. Placeholder species. Post creation links new posts to a species row
--    until an expert verifies them, so it helps if one exists up front.
insert into public.species (scientific_name, common_name, conservation_status)
select 'Unknown', 'Unknown Species', 'Unknown'
where not exists (select 1 from public.species where scientific_name = 'Unknown');
