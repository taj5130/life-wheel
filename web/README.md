# Life Wheel: web app

React 18 + TypeScript (strict) + Vite. Talks to Supabase with `@supabase/supabase-js` v2 (PKCE).
Follows [`../spec/SPEC.md`](../spec/SPEC.md); scoring is a port of
[`../spec/reference/scoring.mjs`](../spec/reference/scoring.mjs) in `src/lib/scoring.ts`.

## Setup

Node 20+ (tested with Node 22).

```bash
cd web
npm install
cp .env.example .env    # then fill in the two values
```

| Variable | Where it comes from |
|---|---|
| `VITE_SUPABASE_URL` | Supabase → Project Settings → API → Project URL |
| `VITE_SUPABASE_ANON_KEY` | Same page, **anon public** key (never the `service_role` key) |
| `VITE_DEMO` | `1` to skip sign-in and use in-memory sample data (nothing is saved) |

`.env` is git-ignored. Set up the database and auth first: [`../supabase/SETUP.md`](../supabase/SETUP.md).

## Run

```bash
npm run dev         # http://localhost:5173, needs .env
npm run dev:demo    # demo mode: sample data, no Supabase needed, "Demo data" badge in the top bar
```

Without `.env` (and without demo mode) the app shows the sign-in screen with a note that it is not connected.

## Test, typecheck, build

```bash
npm run typecheck   # tsc --noEmit, strict
npm test            # Vitest: checks src/lib/scoring.ts against ../spec/scoring-cases.json (read in place)
npm run build       # typecheck + production build into dist/
npm run build:demo  # same, in demo mode (useful for a public preview)
npm run preview     # serve dist/ locally
```

## Structure

```
src/
  lib/        types.ts (shared shapes), scoring.ts (spec section 3), format.ts (dates, display), config.ts (env, Supabase client)
  data/       store.ts (DataStore interface + starter areas), supabaseStore.ts, demoStore.ts
  state/      auth.tsx (session), app.tsx (data, draft check-in, viewed check-in, wheel level), toast.tsx
  components/ Wheel.tsx (spec section 5), TrendChart.tsx, Crumbs, Importance, Confirm, icons
  screens/    SignIn, AuthCallback (/auth/callback), ResetPassword (/reset), Wheel, CheckIn, History, Areas, Account
test/scoring.test.ts
```

Routes: `/` Wheel, `/check-in`, `/history` (`?view=trends` for Trends), `/history/:id`, `/areas`, `/account`,
`/auth/callback`, `/reset`. Signed out, every app route shows sign-in.

## Auth

- Email + password: sign in, create account (shows "Check your email to confirm" when Supabase requires
  confirmation), forgot password (`resetPasswordForEmail`, redirect to `<site>/reset`).
- Email code: `signInWithOtp({ shouldCreateUser: true })`, then `verifyOtp({ type: 'email' })`. The Magic Link
  email template must contain `{{ .Token }}` (see SETUP.md).
- Google and Apple: `signInWithOAuth` with `redirectTo: <site>/auth/callback`.
- The client uses `flowType: 'pkce'` and `detectSessionInUrl: true`, so `/auth/callback` and `/reset` exchange the
  `?code=` themselves. PKCE links only work in the same browser that asked for them; the screens say so if not.
- Sessions persist in localStorage.

## Deploy

Any static host works. Build with `npm run build` and publish `dist/`.

- The app uses client-side routes, so the host must serve `index.html` for unknown paths (SPA fallback).
  `public/_redirects` does this for Netlify and Cloudflare Pages; on Vercel add a rewrite of `/(.*)` to
  `/index.html`; on GitHub Pages copy `index.html` to `404.html`.
- Set `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` in the host's build environment (they are baked in at build time).
- In Supabase → Authentication → URL Configuration set **Site URL** to the deployed origin and add
  `https://<your site>/auth/callback` and `https://<your site>/reset` to **Redirect URLs**
  (plus `http://localhost:5173/**` for development), as in [`../supabase/SETUP.md`](../supabase/SETUP.md).
