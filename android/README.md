# Life Wheel for Android

Kotlin + Jetpack Compose (Material 3), single activity, Navigation Compose with a bottom bar
(Wheel / Check-in / History / Areas; Account opens from the person icon on the Wheel tab).
Package and application id: `com.lifewheel.app`. minSdk 26, compile/target SDK 35.

It follows [`../spec/SPEC.md`](../spec/SPEC.md). Scoring is a pure Kotlin port of
[`../spec/reference/scoring.mjs`](../spec/reference/scoring.mjs) and is checked against
[`../spec/scoring-cases.json`](../spec/scoring-cases.json) on every test run.

## Prerequisites

- JDK 17 or newer (the build targets Java 17; JDK 21 works).
- Android SDK with platform 35 and build-tools 35.0.0 (Android Studio installs these).
- Nothing else: `./gradlew` downloads Gradle 8.14.3.

## Configure

Copy `local.properties.example` to `local.properties` (gitignored) and fill in:

| Key | What |
|---|---|
| `sdk.dir` | Path to the Android SDK (Android Studio writes this for you). |
| `SUPABASE_URL` | Supabase → Project Settings → API → Project URL. |
| `SUPABASE_ANON_KEY` | Same page, the **anon public** key. Never the `service_role` key. |
| `GOOGLE_WEB_CLIENT_ID` | The **Web application** OAuth client ID from Google Cloud (see below). |
| `DEMO` | `true` to run on built-in sample data with no sign-in and no network. |

`-PKEY=value` overrides `local.properties`; environment variables are the last fallback. They are compiled into
`BuildConfig`. Missing values never break the build: without Supabase settings the sign-in screen
says what is missing and offers "Try the demo"; without `GOOGLE_WEB_CLIENT_ID` the Google button
explains that Google sign-in is not set up.

Set up the Supabase project first: [`../supabase/SETUP.md`](../supabase/SETUP.md). In
Authentication → URL Configuration add the redirect URL `lifewheel://auth-callback`.

### Google (native, Credential Manager)

1. In Google Cloud Console create a **Web application** OAuth client (its ID and secret go into
   Supabase → Authentication → Providers → Google) and an **Android** OAuth client for package
   `com.lifewheel.app` with your signing certificate's SHA-1 (`./gradlew signingReport`; add the
   debug and the release SHA-1).
2. In Supabase's Google provider, add the web client ID under "Authorized Client IDs".
3. Put the **web** client ID in `GOOGLE_WEB_CLIENT_ID`.

The app uses supabase-kt `compose-auth` (`rememberSignInWithGoogle`), which shows the Credential
Manager sheet and signs in to Supabase with `signInWithIdToken` and a nonce.

### Apple (browser OAuth)

Follow the Apple section of `supabase/SETUP.md` (Services ID with return URL
`https://<project-ref>.supabase.co/auth/v1/callback`). The app opens Supabase's Apple OAuth flow in
a Custom Tab; Supabase redirects to `lifewheel://auth-callback`, which `MainActivity` receives
(intent filter in `AndroidManifest.xml`) and hands to `handleDeeplinks` (PKCE flow).

### Email

Email + password, 6-digit email codes (`signInWith(OTP)` then `verifyEmailOtp`) and password reset
all use the Email provider. Make sure the Magic Link template contains `{{ .Token }}` (SETUP.md).
"Forgot password?" sends a reset email whose link returns to `lifewheel://auth-callback`; the app
then shows "Set a new password". With PKCE the link carries only a code, so the app recognises it as
a reset because the reset was requested on the same device in the last 24 hours (open the link on
the phone that asked for it).

## Build, run, test

```bash
cd android
./gradlew assembleDebug                 # app/build/outputs/apk/debug/app-debug.apk
./gradlew installDebug                  # onto a connected device or emulator
./gradlew testDebugUnitTest             # scoring cases + view-model tests + screenshot tests (render only)
./gradlew recordRoborazziDebug          # also writes screenshots to app/build/outputs/roborazzi/
./gradlew assembleDebug -PDEMO=true     # demo build with sample data
```

Tests:

- `scoring/ScoringCasesTest` reads `spec/scoring-cases.json` straight from the repository (it walks
  up from the module directory; the Gradle test task also passes the repo root) and checks overall,
  scores, slices, focus rows (order, priority, hot, drag, changes) and insights within `tolerance`.
- `ui/AppViewModelTest` runs check-in, edit, delete, area and starter-set flows against the demo
  repository (Robolectric).
- `screenshots/ScreenshotTest` renders sign-in, wheel (top level, scrolled focus list, drilled into
  Sleep), check-in, history list and detail, trends, areas, account and the two empty states, in
  light and dark, at Pixel 7 size, with Roborazzi on Robolectric (native graphics).

Robolectric's Android 15 runtime jar is downloaded by Gradle (configuration `robolectricSdk`, from
Google's Maven Central mirror because repo1.maven.org rate-limits that large file) and tests run
Robolectric offline against it.

## Code map

```
app/src/main/java/com/lifewheel/app/
  scoring/Scoring.kt          pure Kotlin scoring (no Android imports) + display formatting
  data/Repository.kt          LifeWheelRepository + AuthGateway interfaces, starter areas
  data/SupabaseRepository.kt  spec section 2 calls (select, save_check_in, set_area_archived, ...)
  data/SupabaseAuth.kt        Supabase client, auth flows, Keystore-encrypted session storage
  data/DemoRepository.kt      in-memory data + demo auth (DEMO flag, screenshot tests)
  ui/AppViewModel.kt          app state (StateFlow): data, draft check-in, wheel level, messages
  ui/wheel/WheelCanvas.kt     the wheel (Canvas, spec section 5) with angle/radius hit-testing
  ui/...                      screens: wheel, check-in, history + trends, areas, account, sign-in
```

## Release

1. Create an upload key (`keytool -genkeypair -v -keystore release.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000`)
   and keep it out of git (`*.jks` is ignored).
2. In `local.properties` (or as `-P`/environment variables) set `RELEASE_STORE_FILE` (relative to
   `android/`), `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS`, `RELEASE_KEY_PASSWORD`.
3. `./gradlew bundleRelease` → `app/build/outputs/bundle/release/app-release.aab`. With Play App
   Signing, add the **app signing** certificate's SHA-1 (Play Console → App integrity) to the
   Android OAuth client in Google Cloud, or Google sign-in fails in the Play build.
4. Bump `versionCode` / `versionName` in `app/build.gradle.kts` for each upload.

Minification is off. If you turn on R8 (`isMinifyEnabled = true`), test the release build: keep
rules for the `@Serializable` row classes are in `proguard-rules.pro`, and Ktor / supabase-kt may
need more.

## Known limits

- Sign-in with Supabase, Google and Apple is built but was only compiled and unit tested here, not
  run against a live project.
- On phones the wheel follows the spec's label room (56 dp with more than four wedges), so long
  side labels are truncated ("Wo… 7"); the focus list below the wheel shows full names, and the
  wheel's accessibility description lists every area with its score.
- Undoing a deleted check-in re-creates it with the same values through `save_check_in`; it gets a
  new id and creation time.
