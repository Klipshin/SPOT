-- =============================================================================
-- SPOT · 0012 · Media buckets and egress guards
-- =============================================================================
-- Why this exists: the original project ran out of egress because post,
-- comment, community, and avatar images were stored as base64 data URLs
-- inside table columns. Every feed, search, or notification query then
-- shipped full-size photos (often several MB each, sometimes twice per post).
--
-- From here on:
--   • Images live in Storage buckets. The browser resizes them first
--     (src/utils/uploadImage.ts).
--   • Image columns hold only a storage path or an http(s) URL.
--   • The CHECK constraints below reject data: and blob: values, so the
--     problem can't come back through a new code path.
-- Safe to re-run.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Buckets. Paths are always <user_id>/<timestamp>-<rand>.<ext>.
-- Images arrive already resized. The 5 MB limit is only a backstop.
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('post-media',       'post-media',       true, 5242880, array['image/webp','image/jpeg','image/png','image/gif']),
  ('comment-media',    'comment-media',    true, 5242880, array['image/webp','image/jpeg','image/png','image/gif']),
  ('community-images', 'community-images', true, 5242880, array['image/webp','image/jpeg','image/png','image/gif'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Anyone can read. Users write and delete only inside their own folder.
-- Storage policies can't be written once for several buckets, so loop and
-- generate them.
do $$
declare
  b text;
begin
  foreach b in array array['post-media', 'comment-media', 'community-images'] loop
    execute format('drop policy if exists %I on storage.objects', b || ': read');
    execute format('drop policy if exists %I on storage.objects', b || ': upload own');
    execute format('drop policy if exists %I on storage.objects', b || ': delete own');

    execute format(
      'create policy %I on storage.objects for select using (bucket_id = %L)',
      b || ': read', b);

    execute format(
      'create policy %I on storage.objects for insert to authenticated
         with check (bucket_id = %L and (storage.foldername(name))[1] = (select auth.uid())::text)',
      b || ': upload own', b);

    execute format(
      'create policy %I on storage.objects for delete to authenticated
         using (bucket_id = %L and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()))',
      b || ': delete own', b);
  end loop;
end
$$;

-- -----------------------------------------------------------------------------
-- Guard: image columns may not contain inline image data.
-- Allowed: NULL, '', a storage path, or an http(s) URL of up to 2048 chars.
-- -----------------------------------------------------------------------------
create or replace function public.is_media_ref(value text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select value is null
      or (length(value) <= 2048
          and lower(ltrim(value)) not like 'data:%'
          and lower(ltrim(value)) not like 'blob:%');
$$;

do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('user_profiles',   'profile_picture'),
      ('communities',     'banner_image'),
      ('communities',     'profile_picture'),
      ('posts',           'media_url'),
      ('comments',        'media_url'),
      ('identifications', 'image_url'),
      ('species',         'image_url'),
      ('chat_history',    'image_url')
    ) as t(tbl, col)
  loop
    execute format('alter table public.%I drop constraint if exists %I',
                   r.tbl, r.tbl || '_' || r.col || '_no_inline_image');
    execute format('alter table public.%I add constraint %I check (public.is_media_ref(%I))',
                   r.tbl, r.tbl || '_' || r.col || '_no_inline_image', r.col);
  end loop;
end
$$;
