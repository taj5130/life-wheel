# Life Wheel

Rate the areas of your life from 0 to 10, say how much each matters right now, and see where to focus.
Areas nest as deep as you like; a parent's score is the importance-weighted average of its sub-areas.

| Folder | What | Built with |
|---|---|---|
| `web/` | Web app | React + TypeScript + Vite |
| `ios/` | iPhone app | Swift + SwiftUI |
| `android/` | Android app | Kotlin + Jetpack Compose |
| `supabase/` | Database schema, security rules, setup guide | Postgres + Supabase Auth |
| `spec/` | Shared spec, reference scoring and test cases every app must pass | |

## Getting started

1. Set up Supabase: [`supabase/SETUP.md`](supabase/SETUP.md).
2. Run an app: see [`web/README.md`](web/README.md), [`ios/README.md`](ios/README.md), [`android/README.md`](android/README.md).

## One set of rules, three apps

The scoring rules live in [`spec/SPEC.md`](spec/SPEC.md) and [`spec/reference/scoring.mjs`](spec/reference/scoring.mjs).
`node spec/reference/generate-cases.mjs` writes [`spec/scoring-cases.json`](spec/scoring-cases.json), and each
app's unit tests check their own implementation against it, so the three apps cannot drift apart.
If you change a rule, change the reference, regenerate the cases, and the app tests will show what to update.
