# Setting up Supabase

## 1. Create the project and database

1. Create a project at https://supabase.com/dashboard (free tier is fine).
2. Apply the schema, either way:
   - **Dashboard:** SQL Editor → paste `migrations/20261209000000_init.sql` → Run.
   - **CLI:** `supabase link --project-ref <ref>` then `supabase db push`.
3. Project Settings → API: copy the **Project URL** and the **anon public key**. Each app's README
   says where they go. The anon key is meant to be public; never put the `service_role` key in an app.

## 2. Auth settings

Authentication → URL Configuration:

- **Site URL:** where the web app is hosted, e.g. `https://lifewheel.example.com`
  (`http://localhost:5173` while developing).
- **Redirect URLs:** add
  - `lifewheel://auth-callback` (iOS and Android)
  - `https://<your site>/auth/callback` and `https://<your site>/reset`
  - `http://localhost:5173/**` (local web development)

### Email + password, and email codes

Authentication → Providers → Email: enabled (default). Decide whether to require email confirmation.

The apps sign in by **6-digit code** rather than by clicking a link, which works the same on every
platform. Authentication → Email Templates → **Magic Link**: make sure the body includes the code:

```html
<h2>Your Life Wheel sign-in code</h2>
<p>Enter this code in the app: <strong>{{ .Token }}</strong></p>
<p>It expires in one hour.</p>
```

Do the same in the **Confirm signup** template if you require confirmation and want codes there too.

Supabase's built-in email sender is limited to a few emails an hour. Before real use, set up your own
SMTP server (Project Settings → Authentication → SMTP Settings), e.g. Resend, Postmark or SES.

### Google

1. Google Cloud Console → APIs & Services → Credentials. Create OAuth client IDs:
   - **Web application**: authorised redirect URI
     `https://<project-ref>.supabase.co/auth/v1/callback`. This ID and its secret go into Supabase.
   - **Android**: package `com.lifewheel.app` and your signing certificate's SHA-1
     (`./gradlew signingReport`). Needed for native Google sign-in on Android.
   - **iOS** (optional; the iOS app uses the web flow).
2. Supabase → Authentication → Providers → Google: enable, paste the **web** client ID and secret.
   Under "Authorized Client IDs" add the web client ID (the Android app sends ID tokens issued for it).

### Apple

Requires an Apple Developer account.

1. Certificates, Identifiers & Profiles → Identifiers:
   - App ID `com.lifewheel.app` with **Sign in with Apple** enabled (used by the iOS app natively).
   - A **Services ID** (e.g. `com.lifewheel.web`) with Sign in with Apple enabled, domain
     `<project-ref>.supabase.co`, return URL `https://<project-ref>.supabase.co/auth/v1/callback`
     (used by web and Android).
2. Keys → create a key with Sign in with Apple; download the `.p8`.
3. Supabase → Authentication → Providers → Apple: enable. Client IDs: `com.lifewheel.app,com.lifewheel.web`.
   Generate the secret JWT from the `.p8` (Supabase's docs link a generator). It expires after
   6 months, so put a reminder in your calendar to renew it.

## 3. Check the database rules (optional)

```bash
cd supabase/tests && npm install && npm test
```

Runs the schema in an embedded Postgres and checks that users cannot see or change each other's data.
