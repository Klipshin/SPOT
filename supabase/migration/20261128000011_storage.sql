-- =============================================================================
-- SPOT · 0011 · Storage buckets and policies
-- =============================================================================
-- Buckets the code uploads to:
--   profile-pictures  <user_id>/<timestamp>.<ext>     services.ts (profileService)
--   expert-files      <user_id>/<timestamp>.<ext>     services.ts (expertService)
--   chat-images       <timestamp>-<random>.<ext>      AI_chat.tsx (bucket root)
--
-- Post, comment, and community image buckets are in 0012.
--
-- expert-files is PUBLIC because the admin pages open documents with
-- getPublicUrl(). Anyone who has a file's URL can read it. Before production,
-- make the bucket private and switch expertService.getFileUrl to
-- createSignedUrl().
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('profile-pictures', 'profile-pictures', true,  5242880,   -- 5 MB, matches services.ts
     array['image/*']),
  ('expert-files',     'expert-files',     true,  10485760,  -- 10 MB, matches services.ts
     array['application/pdf',
           'application/msword',
           'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
           'image/jpeg',
           'image/png']),
  ('chat-images',      'chat-images',      true,  20971520,  -- 20 MB
     array['image/*'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- -----------------------------------------------------------------------------
-- profile-pictures: anyone can read. A user writes only inside their own
-- <user_id>/ folder.
-- -----------------------------------------------------------------------------
drop policy if exists "profile-pictures: read"        on storage.objects;
drop policy if exists "profile-pictures: upload own"  on storage.objects;
drop policy if exists "profile-pictures: update own"  on storage.objects;
drop policy if exists "profile-pictures: delete own"  on storage.objects;

create policy "profile-pictures: read" on storage.objects
  for select using (bucket_id = 'profile-pictures');

create policy "profile-pictures: upload own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'profile-pictures'
              and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "profile-pictures: update own" on storage.objects
  for update to authenticated
  using      (bucket_id = 'profile-pictures'
              and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'profile-pictures'
              and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "profile-pictures: delete own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'profile-pictures'
         and (storage.foldername(name))[1] = (select auth.uid())::text);

-- -----------------------------------------------------------------------------
-- expert-files: the applicant writes to their own folder. The applicant and
-- admins can list and delete. Public URLs still work because the bucket is
-- public.
-- -----------------------------------------------------------------------------
drop policy if exists "expert-files: read own or admin"   on storage.objects;
drop policy if exists "expert-files: upload own"          on storage.objects;
drop policy if exists "expert-files: delete own or admin" on storage.objects;

create policy "expert-files: read own or admin" on storage.objects
  for select to authenticated
  using (bucket_id = 'expert-files'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()));

create policy "expert-files: upload own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'expert-files'
              and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "expert-files: delete own or admin" on storage.objects
  for delete to authenticated
  using (bucket_id = 'expert-files'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()));

-- -----------------------------------------------------------------------------
-- chat-images: files go in the bucket root, so ownership comes from
-- owner_id, which Storage sets to the uploader.
-- -----------------------------------------------------------------------------
drop policy if exists "chat-images: read"        on storage.objects;
drop policy if exists "chat-images: upload"      on storage.objects;
drop policy if exists "chat-images: delete own"  on storage.objects;

create policy "chat-images: read" on storage.objects
  for select using (bucket_id = 'chat-images');

create policy "chat-images: upload" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'chat-images');

create policy "chat-images: delete own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'chat-images' and owner_id = (select auth.uid())::text);
