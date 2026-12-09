# Life Wheel for iPhone

SwiftUI app (iOS 17+) that follows [`../spec/SPEC.md`](../spec/SPEC.md). Scoring lives in a small
Foundation-only Swift package, `LifeWheelCore`, that is tested against the shared
[`../spec/scoring-cases.json`](../spec/scoring-cases.json).

> **Not compiled in the authoring environment.** This code was written in a Linux container without
> Xcode or a Swift toolchain. Third-party APIs were checked against the pinned supabase-swift source,
> but nothing here has been built or run yet. Expect to fix a few compile errors on first build; see
> [Unverified](#unverified) for the likeliest spots.

## Layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec for the `LifeWheel` app target. The `.xcodeproj` is generated, not committed. |
| `Config/Base.xcconfig` | Build settings; optionally includes `Secrets.xcconfig`. |
| `Config/Secrets.example.xcconfig` | Template for your Supabase URL and anon key (copy to `Secrets.xcconfig`, gitignored). |
| `LifeWheelCore/` | Swift package: models, scoring (port of `spec/reference/scoring.mjs`), display formatting, check-in drafts, wheel geometry and hit testing. Tests in `Tests/`. |
| `LifeWheel/App` | App entry, `AppModel` (`@Observable` app state), config, colour and type tokens. |
| `LifeWheel/Data` | `Backend` protocol (auth + data), `SupabaseBackend`, in-memory `DemoBackend`. |
| `LifeWheel/Views` | Sign in, Wheel, Check-in, History (+ Trends), Areas, Account. |

## Prerequisites

- macOS with **Xcode 16.3 or later** (supabase-swift 2.55 declares `swift-tools-version: 6.1`).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- A Supabase project set up as in [`../supabase/SETUP.md`](../supabase/SETUP.md) (not needed for demo mode).

## Configure

```bash
cd ios
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
```

Edit `Config/Secrets.xcconfig`:

```
SUPABASE_URL = https:/$()/YOUR-PROJECT-REF.supabase.co
SUPABASE_ANON_KEY = eyJhbGciOi...
DEVELOPMENT_TEAM = ABCDE12345
```

**The `//` pitfall:** in `.xcconfig` files `//` starts a comment, even inside a value, so
`SUPABASE_URL = https://abcd.supabase.co` silently becomes `https:`. Write `https:/$()/abcd.supabase.co`:
`$()` is an empty variable that splits the two slashes. The app treats a URL without a host as missing
and falls back to demo mode, so if you unexpectedly see demo data, check this first.

The values reach the app through Info.plist keys `SupabaseURL` / `SupabaseAnonKey`
(`$(SUPABASE_URL)` / `$(SUPABASE_ANON_KEY)` in `project.yml`) and are read in `App/AppConfig.swift`.

**Demo mode** (in-memory sample data, always signed in, nothing saved) is used when:
- the app is launched with the `DEMO` argument (the generated `LifeWheelDemo` scheme does this), or
- `SUPABASE_URL` / `SUPABASE_ANON_KEY` are empty or missing, or
- the code runs in an Xcode preview.

## Generate, build, run

```bash
cd ios
xcodegen generate        # writes LifeWheel.xcodeproj, LifeWheel/Info.plist, LifeWheel/LifeWheel.entitlements
open LifeWheel.xcodeproj
```

Pick the `LifeWheel` scheme (Supabase) or `LifeWheelDemo` (sample data), choose an iPhone simulator, Run.
Xcode resolves supabase-swift 2.55.8 on first open (Swift Package Manager).

Re-run `xcodegen generate` after adding or removing source files, or after editing `project.yml`.

## Tests

The scoring tests read `../spec/scoring-cases.json` in place (via `#filePath`), so they must run
from a checkout of the whole repository:

```bash
cd ios/LifeWheelCore
swift test
```

They check every expected value in the case file (check-in order, overall, every area's score, wheel
slices, focus rows with order/priority/hot/drag/changes, insights) within its `tolerance`, plus
formatting, drafts and wheel hit testing. The package is Foundation-only, so it should also run on
Linux with a Swift 5.9+ toolchain.

## Sign-in setup

Follow [`../supabase/SETUP.md`](../supabase/SETUP.md) first (redirect URL `lifewheel://auth-callback`,
email template with `{{ .Token }}`, Google and Apple providers). iOS specifics:

- **Sign in with Apple** is native (`AuthenticationServices`), sending the ID token and the raw nonce to
  `signInWithIdToken` (Apple gets the SHA-256 of the nonce). It needs:
  - `DEVELOPMENT_TEAM` set, and the App ID `com.lifewheel.app` with the Sign in with Apple capability
    (the entitlement is generated from `project.yml`);
  - `com.lifewheel.app` in Supabase → Auth → Providers → Apple → Client IDs.
  - It works on a real device or a simulator signed into an Apple Account.
- **Google** uses Supabase's OAuth flow in an `ASWebAuthenticationSession` with redirect
  `lifewheel://auth-callback` (PKCE). Only the Google *web* client configured in Supabase is needed.
  Before shipping, swap the placeholder "G" symbol on the button for Google's official logo asset,
  as Google's branding rules require.
- **Email**: one-time 6-digit code (`signInWithOTP` + `verifyOTP(type: .email)`) or password
  (sign in, create account, reset email). Confirmation and reset links open the app through the
  `lifewheel` URL scheme (`onOpenURL`); after a reset link the app asks for a new password.
- Sessions are stored in the Keychain by supabase-swift and persist across launches.
- **Delete account** calls `rpc('delete_my_account')`, then signs out locally (App Store requirement).

## Unverified

Nothing has been compiled. What I am least sure of, roughly in order:

1. **SwiftUI details** that vary by SDK: `AttributedString` attributes used in `Text`/`Canvas`
   (`inlinePresentationIntent`, `foregroundColor`), `accessibilityChildren` on the wheel, Swift Charts
   modifiers in `TrendsView`, `SignInWithAppleButton` styling. All are iOS 17 APIs, but check the warnings.
2. **Concurrency diagnostics.** The project builds in Swift 5 language mode (`SWIFT_VERSION: 5.0`).
   With Xcode 16+/26 SDKs some `Sendable` / main-actor warnings are possible; none should be errors in
   Swift 5 mode. Don't switch to Swift 6 mode without reviewing them.
3. **supabase-swift behaviour** beyond signatures: the PKCE flow for email links (confirmation and
   reset links must be opened on the same device that asked for them), and `emitLocalSessionAsInitialSession: true`
   (an expired stored session is shown as signed in until the refresh succeeds or fails).
4. **XcodeGen output**: `#include?` of the optional secrets file, the `LifeWheelDemo` scheme's
   launch argument, and that the generated Info.plist and entitlements are excluded from resources.
5. Layout on small screens and with the largest Dynamic Type sizes has not been looked at.
6. The wheel's label truncation uses the web app's character-width estimate rather than measured text.
