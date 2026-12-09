# Life Wheel

Rate the areas of your life from 0 to 10, say how much each matters right now, and see where to focus.
Areas nest as deep as you like; a parent's score is the importance-weighted average of its sub-areas.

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
