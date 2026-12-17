# Life Wheel

Rate the areas of your life from 0 to 10, say how much each matters right now, and see where to focus.
Areas nest as deep as you like; a parent's score is the importance-weighted average of its sub-areas.

## Screenshots

iPhone, with the demo data (`DEMO` launch argument).

| Wheel | Inside an area | Where to focus |
|---|---|---|
| <img src="docs/screenshots/wheel.png" width="250" alt="The wheel: every sub-area as a slice, width is importance, fill is score, coloured by priority"> | <img src="docs/screenshots/drill.png" width="250" alt="Tapping Health & body opens its own wheel of sub-areas"> | <img src="docs/screenshots/focus.png" width="250" alt="Where to focus: areas and next steps ranked by importance × (10 − score)"> |

| An area | Check-in | Trends |
|---|---|---|
| <img src="docs/screenshots/area.png" width="250" alt="An area's page: what a 10 looks like, and a project broken into steps"> | <img src="docs/screenshots/check-in.png" width="250" alt="A check-in, one top-level area at a time, with its sub-areas nested inside"> | <img src="docs/screenshots/trends.png" width="250" alt="Score and importance over time for each area"> |

| Dark mode | Large widget | Medium widget |
|---|---|---|
| <img src="docs/screenshots/dark.png" width="250" alt="The wheel in dark mode"> | <img src="docs/screenshots/widget-large.png" width="250" alt="Large widget: the wheel and where to focus, a page at a time"> | <img src="docs/screenshots/widget-medium.png" width="250" alt="Medium widget"> |

## See it in action

| Explore the wheel | Check in | Tick things off |
|---|---|---|
| <img src="docs/demo/wheel.gif" width="240" alt="Tapping into Health and body, then Sleep, and switching length to priority"> | <img src="docs/demo/check-in.gif" width="240" alt="Dragging sliders in a check-in"> | <img src="docs/demo/focus.gif" width="240" alt="Marking a task done, adding a task, and ticking off a project step"> |

## What it does

- **The wheel.** Each area is a slice: as wide as it matters to you, as long and as coloured as its score
  or its priority. Tap a slice to open that area's own wheel, as many levels deep as you like.
- **Where to focus.** Every area and next step is ranked by importance × (10 − score), so what matters most
  and scores lowest comes first. Tap a row to see the sum.
- **Check-ins.** One top-level area at a time, a slider for each sub-area, notes, and "what a 10 looks
  like" under each slider. Full, quick-scores and focus-only modes.
- **Area pages.** What a 10 looks like, next steps (short, medium or long term, with their own importance),
  projects broken into steps, the area's trend and past notes.
- **Fading and practice areas.** Things that wear off (dusting, practising guitar): Did it sets them to 10,
  and they fade once they're overdue. Due by a time of day or by the end of the day, with reminders.
- **History and trends**, **Home and Lock Screen widgets**, your own colours, dark mode.
- **Private.** No account, no server, no analytics. Automatic daily backups on the device, and export to a
  file whenever you like.

The iPhone app has the most features; the web and Android apps share the scoring rules and export format.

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

## Contributing

Bug reports, ideas and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Support

Life Wheel is free, with no ads, and it stays that way. If it helps you, you can support it through
[my site](https://taj5130.github.io/#support).

## License

The code is under the [MIT License](LICENSE): use it, change it and build on it. Please give your own
version a different name and icon, so people can tell it apart from Life Wheel on the App Store.
