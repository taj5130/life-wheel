# Life Wheel

Rate the areas of your life from 0 to 10, say how much each matters right now, and see where to focus.
Areas nest as deep as you like; a parent's score is the importance-weighted average of its sub-areas.

## Screenshots

iPhone, with the demo data (`DEMO` launch argument).

| Wheel | Check-in | Trends |
|---|---|---|
| <img src="docs/screenshots/wheel.png" width="250" alt="The wheel: wedge width is importance, fill is score; where to focus below"> | <img src="docs/screenshots/check-in.png" width="250" alt="A check-in, one top-level area at a time, with a slider per area"> | <img src="docs/screenshots/trends.png" width="250" alt="Score and importance over time for each area"> |

| Areas | Colours | Widgets |
|---|---|---|
| <img src="docs/screenshots/areas.png" width="250" alt="The areas tree"> | <img src="docs/screenshots/colours.png" width="250" alt="Picking the app's colours with the wheel in view"> | <img src="docs/screenshots/widget-large.png" width="250" alt="Large widget: the wheel and where to focus, a page at a time"><br><br><img src="docs/screenshots/widget-medium.png" width="250" alt="Medium widget"> |

| Folder | What | Built with |
|---|---|---|
| `web/` | Web app | React + TypeScript + Vite |
| `ios/` | iPhone app | Swift + SwiftUI |
| `android/` | Android app | Kotlin + Jetpack Compose |
| `spec/` | Shared spec, reference scoring and test cases every app must pass | |

## Your data stays on your device

No account and no server. iOS stores data with SwiftData and can sync it through your own iCloud;
Android stores it locally and includes it in Android backups; the web app keeps it in the browser.
Export / Import moves everything between devices and platforms as one JSON file
([`spec/export-format.md`](spec/export-format.md)).

A version with Supabase sign-in and a shared database is kept on the `supabase-backend` branch.

## Getting started

Run an app: see [`web/README.md`](web/README.md), [`ios/README.md`](ios/README.md), [`android/README.md`](android/README.md).

## One set of rules, three apps

The scoring rules live in [`spec/SPEC.md`](spec/SPEC.md) and [`spec/reference/scoring.mjs`](spec/reference/scoring.mjs).
`node spec/reference/generate-cases.mjs` writes [`spec/scoring-cases.json`](spec/scoring-cases.json), and each
app's unit tests check their own implementation against it, so the three apps cannot drift apart.
If you change a rule, change the reference, regenerate the cases, and the app tests will show what to update.
