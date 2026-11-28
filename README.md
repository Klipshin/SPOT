# SPOT: Species Protection & Online Tracking

SPOT is a community wildlife-sighting app focused on Philippine biodiversity.
Users photograph a living thing, an AI model (Google Gemini) suggests the
species, and they post the sighting with a map pin to a community. Verified
experts can confirm the species and add safety guidance. Admins review expert
applications, handle user reports, and suspend accounts.

**Stack:** Next.js 16 (App Router, Turbopack) · React 19 · TypeScript ·
Tailwind CSS 4 · Supabase (Postgres, Auth, Storage) · Google Gemini ·
Leaflet maps · Wikipedia and iNaturalist APIs for species info.

---

## Quick start

```bash
npm install
cp .env.example .env.local      # then fill it in (see below)
# set up the database (see "Database setup")
npm run dev                      # http://localhost:3000
```

| Script          | What it does                    |
| --------------- | ------------------------------- |
| `npm run dev`   | Dev server (Turbopack)          |
| `npm run build` | Production build                |
| `npm start`     | Serve the production build      |
| `npm run lint`  | ESLint                          |

---

## Environment variables

Every variable is documented in [`.env.example`](.env.example).

| Variable                        | Where it is used | Required |
| ------------------------------- | ---------------- | -------- |
| `NEXT_PUBLIC_SUPABASE_URL`      | Browser + server | ✅ |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Browser + server (anon / publishable key) | ✅ |
| `SUPABASE_SERVICE_ROLE_KEY`     | **Server only**: all `src/app/api/**` routes and admin login | ✅ |
| `NEXT_PUBLIC_SITE_URL`          | OAuth `redirectTo`, User-Agent for external APIs | ✅ |
| `GEMINI_KEY`                    | `/api/identify`, `/api/chat`, `/api/ai/chat` | ✅ |
| `ADMIN_EMAILS`                  | Middleware gate for `/admin`, login, OAuth callback | ✅ for admin |
| `ADMIN_PASSWORD`                | Env-based admin login | ✅ for admin |
| `ADMIN_EMAIL`                   | Legacy single-admin fallback | optional |
| `NEXT_PUBLIC_GEMINI_API_KEY`    | Legacy fallback for `GEMINI_KEY`. Avoid it: it ends up in browser code. | no |

---

## Database setup (Supabase)

The whole schema is in [`supabase/migration/`](supabase/migration). The files
are numbered and **must run in order**. Every file can be re-run safely.

| #    | File | What it creates |
| ---- | ---- | --------------- |
| 0001 | `helpers_and_admins`           | `set_updated_at()`, `app_admins`, `is_admin()`, `is_privileged()` |
| 0002 | `user_profiles`                | Profiles, plus a trigger on `auth.users` that creates one per signup |
| 0003 | `experts`                      | Expert applications, plus a guard so users can't self-verify |
| 0004 | `species_and_identifications`  | `species`, `safety_protocols`, `identifications`, `expert_validations` |
| 0005 | `communities`                  | `communities`, `community_members`, `flairs` |
| 0006 | `posts_comments_votes`         | `posts`, `post_flairs`, `comments`, `votes` |
| 0007 | `reports_and_moderation`       | `reports`, `moderation_logs` |
| 0008 | `chat_history`                 | AI chat history |
| 0009 | `functions_and_counters`       | Member/vote counter triggers and the RPCs the app calls |
| 0010 | `rls_policies`                 | Row Level Security for every table |
| 0011 | `storage`                      | Buckets `profile-pictures`, `expert-files`, `chat-images` and their policies |
| 0012 | `media_buckets_and_egress_guards` | Buckets `post-media`, `comment-media`, `community-images`, plus CHECK constraints that reject base64 or `blob:` values in image columns |
| seed | [`supabase/seed.sql`](supabase/seed.sql) | Admin emails and a placeholder species |

### Option A: SQL Editor (no tooling)

1. Create a project at [supabase.com](https://supabase.com).
2. Open **SQL Editor**. Paste and run each file in `supabase/migration/` in
   numeric order.
3. Edit `supabase/seed.sql`: replace `admin@example.com` with your
   `ADMIN_EMAILS` values. Then run it.

### Option B: Supabase CLI

The CLI looks for `supabase/migrations` (plural), so link or copy the folder
first:

```bash
npx supabase login
npx supabase link --project-ref <project-ref>
cp -r supabase/migration supabase/migrations
npx supabase db push
psql "<connection-string>" -f supabase/seed.sql   # or paste it into the SQL Editor
```

### Supabase dashboard settings

These settings live in the dashboard, not in SQL:

1. **Authentication → URL Configuration**
   - Site URL: your `NEXT_PUBLIC_SITE_URL`
   - Redirect URLs: `http://localhost:3000/**` and `https://<your-domain>/**`
2. **Authentication → Providers**
   - **Email**: email signup sends people straight to
     `/auth/expert-verification`, which uploads files as the signed-in user.
     If **Confirm email** is on, there is no session yet and those uploads
     fail. Turn it off for local development, or change the signup flow.
   - **Google** and **Facebook** (optional): add the client ID and secret.
     In the provider's console, the authorised redirect URI is
     `https://<project-ref>.supabase.co/auth/v1/callback`.
3. **Authentication → Email Templates**. `/auth/confirm` expects
   `token_hash`, so edit the templates:
   - Confirm signup:
     `{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email&next=/initial-setup`
   - Reset password:
     `{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=recovery&next=/auth/reset-password`

### Admins

Admin access is controlled in **two places**, and they must match:

- `ADMIN_EMAILS` in `.env`: lets the account into `/admin/*` (middleware and
  login).
- the `public.app_admins` table: lets the admin pages read and update all
  users, experts and reports through RLS.

Sign in at `/auth/login` with an admin email and `ADMIN_PASSWORD`. The first
login creates the auth user automatically.

---

## How the data layer works

- **API routes** (`src/app/api/**`) check the user with the session client,
  then read and write with the **service-role client**
  (`src/utils/supabase/admin.ts`), which bypasses RLS.
- **Browser code** (`src/lib/services.ts`, `src/lib/hooks/*`, admin pages,
  `NotificationBell`, `AI_chat`) uses the anon client, so **RLS applies**. The
  policies in `0010_rls_policies.sql` match exactly what this code does.
- **Images**: every image is resized in the browser
  (`src/utils/uploadImage.ts`, longest edge 512–1600 px, WebP or JPEG) and
  uploaded to a Storage bucket. Only the **storage path** goes in the
  database. API routes (`src/utils/mediaRef.ts`) and DB constraints
  (migration 0012) both reject base64 and `blob:` values. See
  [Egress](#egress) for why.
- **Counters**: `communities.member_count` and `posts.upvotes/downvotes` are
  kept in sync by triggers. Feed and community list routes read these columns
  instead of counting `votes`.

### Egress

The original Supabase project died because it ran out of egress. The causes,
all fixed now:

| Cause | Fix |
| ----- | --- |
| Post, comment, community, and avatar images stored as multi-MB base64 strings in table columns, so every feed or search query downloaded full photos (the feed fetched each post image twice) | Resize in the browser, upload to Storage, store the path. The DB rejects inline images |
| The feed reloaded on every auth event (hourly token refresh, tab refocus) | `SupabaseProvider` keeps the session object stable for the same user. Effects depend on the user id |
| 20 comment requests on every dashboard feed load | Comments load when a post's comment modal opens |
| Search request on every keystroke, no limit, returned banner images | 300 ms debounce, `limit(10)`, banner not selected |
| Notification bell polled every 30 s in every tab, including background tabs | Polls every 60 s, only while the tab is visible. Recent 100 posts and comments only |
| Per-post vote count queries (or full vote-row downloads) | Read `posts.upvotes/downvotes` |

On the new project, turn on **usage alerts** (and a spend cap) in the
Supabase dashboard so a spike is caught early.

### Main tables

```
auth.users ─1:1─ user_profiles ─1:1─ experts ─1:n─ expert_validations
                      │                                   │
                      ├─< community_members >─ communities ─< flairs
                      │                            │            │
                      ├──────────< posts >─────────┘      post_flairs
                      │             │  └── identifications ── species ─< safety_protocols
                      ├─< comments ─┘
                      ├─< votes  (on a post OR a comment)
                      ├─< reports / moderation_logs
                      └─< chat_history
```

---

## Project structure

```
middleware.ts                 Session refresh, auth gate, /admin gate
src/
  app/
    (auth)/auth/callback      OAuth code exchange + post-login routing
    (auth)/auth/confirm       Email OTP / recovery verification
    auth/*                    Login, signup, expert verification, password reset
    initial-setup/            Username + avatar onboarding
    dashboard/  dashboard-expert/   Main feeds
    community/[id]/           Community page
    profile/ profile-expert/ settings/
    ai-chat/  AI_chat/        Identify-by-photo chat
    admin/                    Admin dashboard, users, reports, analytics
    api/                      Route handlers (service role)
  components/                 UI (modals, admin cells, auth forms, ...)
  lib/
    services.ts               Browser-side Supabase data access
    auth-actions.ts           Server actions: login/signup/OAuth/reset
    hooks/                    useProfiles, useExperts, useAdmin, ...
  utils/supabase/             Browser, server, middleware, and admin clients + models.ts
supabase/
  migration/                  Schema (run in order)
  seed.sql                    Admin emails + placeholder data
```

---

## Known issues and security notes

- **`npm run build` stops while prerendering `/auth/login`**:
  `useSearchParams()` must be wrapped in a `<Suspense>` boundary
  (Next.js `missing-suspense-with-csr-bailout`). Compilation and type
  checking pass. `npm run dev` is not affected.
- **`expert-files` is a public bucket.** The admin pages open documents with
  `getPublicUrl()`, so anyone who has a file's URL can read it. Before
  production, make the bucket private and switch to `createSignedUrl()`.
- **Admin login** works by temporarily setting a password on the admin's auth
  user with the service role. Keep `ADMIN_PASSWORD` strong. Remove the debug
  `console.log` in `login()` before production.
- **Placeholder species**: post creation links a new post to whatever species
  row comes first (`species … limit(1)`). Until an expert verifies the post,
  it can show an unrelated species.
- `src/app/settings/page.tsx` filters `user_profiles` by `id`. The schema
  provides `id` as a generated alias of `user_id` for this page.
