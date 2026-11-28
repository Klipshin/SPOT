# AGENT.md

Guide for AI coding agents (and new contributors) working in this repository.
Read it before you change data access, auth, or the database.

## Project

SPOT (Species Protection & Online Tracking) is a Next.js 16 App Router app
backed by Supabase. Users identify wildlife from photos (Gemini), post
sightings to communities, vote and comment. Verified experts confirm species.
Admins moderate. Product focus: Philippine biodiversity.

## Commands

```bash
npm install
npm run dev      # next dev --turbopack, http://localhost:3000
npm run build    # next build --turbopack (also the type check)
npm run lint     # eslint
```

There is no test suite. Check changes with `npm run build` and by exercising
the affected page.

## Layout

| Path | Purpose |
| ---- | ------- |
| `middleware.ts` → `src/utils/supabase/middleware.ts` | Refreshes the session, redirects anonymous users to `/auth/login`, blocks non-admins from `/admin` |
| `src/app/api/**/route.ts` | Route handlers. They authenticate with the session client, then use the **service-role** client |
| `src/lib/services.ts`, `src/lib/hooks/*` | **Browser-side** data access with the anon client (RLS applies) |
| `src/lib/auth-actions.ts` | Server actions: login (including env-based admin), signup, OAuth, password reset |
| `src/utils/supabase/` | `client.ts` (browser singleton, returns `null` during SSR), `server.ts` (cookies), `admin.ts` (service role), `models.ts` (TS types) |
| `src/utils/imageUrl.ts` | Turns stored paths into public URLs. Leaves base64 and full URLs unchanged |
| `supabase/migration/` | The full schema, numbered. Source of truth for the DB |
| `supabase/seed.sql` | Admin emails and a placeholder species |

## Database rules

1. **Schema changes go in a new numbered file** in `supabase/migration/`
   (`YYYYMMDDHHMMSS_name.sql`). Do not edit a migration that has already been
   applied to a shared project. Write idempotent SQL (`if not exists`,
   `create or replace`, `drop policy if exists`, then `create policy`).
2. **Update `src/utils/supabase/models.ts`** whenever you change columns.
3. **Do not rename these FK constraints.** Code uses them as PostgREST embed
   hints: `posts_user_id_fkey`, `posts_community_id_fkey`,
   `comments_user_id_fkey`, `votes_user_id_fkey`.
4. **Avoid ambiguous embeds.** `community_members` and `votes` enforce
   uniqueness with unique *indexes*, not constraints, so PostgREST does not
   read them as many-to-many links. If you add another FK from a table to
   `user_profiles`, existing un-hinted embeds such as `user_profiles (...)`
   may start failing with PGRST201. Add `!<fk_name>` hints when needed.
5. **RLS matters only for browser queries.** If you add a query in a client
   component, hook, or `services.ts`, check `0010_rls_policies.sql` allows it.
   Otherwise it returns empty results silently. API routes bypass RLS, so they
   must do their own authorization: check `auth.getUser()`, ownership, and
   moderator role.
6. **Protected columns** are enforced by triggers, not by the UI:
   `user_profiles.is_suspended` and `experts.is_verified/verified_at` can be
   changed only by admins (`app_admins`), service role, or the SQL editor
   (`is_privileged()`).
7. **Counters** (`communities.member_count/active_members`,
   `posts.upvotes/downvotes`) are kept in sync by triggers. Don't write them
   by hand. The `increment_*` / `decrement_*` RPCs exist only for old call
   sites and just recount.
8. `votes` rows target exactly one of `post_id` / `comment_id`, enforced by a
   CHECK constraint.

## Auth and roles

- **Profile row**: the trigger `on_auth_user_created` inserts
  `user_profiles(user_id, is_expert)` for every new auth user. A `username` of
  NULL means onboarding is not finished, and the user is sent to
  `/initial-setup`.
- **Expert**: `user_profiles.is_expert = true` plus a row in `experts`. The
  expert is verified once an admin sets `experts.is_verified = true`.
- **Moderator**: `community_members.community_role = true`. The community
  creator gets this.
- **Admin**: the email must be in **both** `ADMIN_EMAILS` (env, for routing)
  and `public.app_admins` (DB, for RLS). Keep them in sync.
- **Suspended**: `user_profiles.is_suspended = true`. Login and the OAuth
  callback sign the user out.

## Storage

| Bucket | Path | Notes |
| ------ | ---- | ----- |
| `profile-pictures` | `<user_id>/<ts>.<ext>` | public, 5 MB, images |
| `expert-files` | `<user_id>/<ts>.<ext>` | **public** (admin uses `getPublicUrl`), 10 MB, pdf/doc/docx/jpg/png |
| `chat-images` | `<ts>-<rand>.<ext>` (root) | public, 20 MB, images |
| `post-media` | `<user_id>/<ts>-<rand>.<ext>` | public, 5 MB, images |
| `comment-media` | `<user_id>/<ts>-<rand>.<ext>` | public, 5 MB, images |
| `community-images` | `<user_id>/<ts>-<rand>.<ext>` | public, 5 MB, banners and community avatars |

## Egress rules (the original project died from egress)

- **Never store image bytes in the database.** Upload with
  `uploadImage(bucket, file, IMAGE_PRESETS.x)` from
  `src/utils/uploadImage.ts`. It resizes, uploads, and returns a storage
  path. Save the path, and turn it into a URL at render time with
  `src/utils/imageUrl.ts`. API routes validate image fields with
  `invalidMediaRef()` (`src/utils/mediaRef.ts`). The DB rejects
  `data:`/`blob:` values with `*_no_inline_image` CHECK constraints
  (migration 0012).
- Use `URL.createObjectURL(file)` for previews, not `readAsDataURL`. A data
  URL must never reach a request body.
- **List queries select only the columns the UI renders.** Always add
  `.limit()`. Prefer the counter columns (`posts.upvotes/downvotes`,
  `communities.member_count`) over counting rows.
- **Effects depend on `session?.user?.id`, not on `session`.**
  `SupabaseProvider` keeps the session object stable, so don't undo that.
- **No per-item request fan-out** (one fetch per post). Load details on
  demand or batch them.
- **Polling must pause while the tab is hidden** (see `NotificationBell`).
  Debounce input-driven queries.

## External services

- **Gemini** (`@google/generative-ai`): tries `gemini-2.5-flash`, then
  `gemini-2.5-pro`, then `gemini-2.5-flash-lite`. Routes: `/api/identify`
  (image → JSON predictions), `/api/chat`, `/api/ai/chat` ("Chika" persona).
  The key is `GEMINI_KEY`, server side only.
- **Wikipedia REST** and **iNaturalist** add details to predictions in
  `/api/identify`. Both use `NEXT_PUBLIC_SITE_URL` in the User-Agent.

## Conventions

- TypeScript, functional React components, Tailwind. Client components start
  with `"use client"`.
- Import with `@/src/...`.
- In API routes, call `await params`. Next 16 passes `params` as a Promise.
- Use the browser client only on the client. `createClient()` from
  `utils/supabase/client.ts` returns `null` during SSR.
- Never import `utils/supabase/admin.ts` into client code, and never expose
  `SUPABASE_SERVICE_ROLE_KEY`.

## Known issues (do not "fix" them by accident; fix them on purpose)

- `npm run build` fails while prerendering `/auth/login`: `useSearchParams()`
  needs a `<Suspense>` boundary. Compile and type check pass.
- The feed route still makes several queries per post (identification,
  expert status, comment count, flairs). They are small now, but batching
  them would cut latency.
- `api/posts/[id]/vote` calls `increment_*` when a vote is **removed**. This
  is harmless because the RPCs recount.
- `api/communities/[id]/posts/create` links new posts to the first `species`
  row it finds, which may be unrelated.
- `settings/page.tsx` filters on `user_profiles.id`. That works only because
  `id` is a generated alias of `user_id`.
- `login()` has debug `console.log` output about the admin password check.
  Remove it before production.
- `expert-files` should become private with signed URLs before production.
- `chat_history.session_id` exists, but the app does not write it yet.
