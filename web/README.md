# Life Wheel: web app

React 18 + TypeScript (strict) + Vite. Local-first: no account, no server, no network calls. Data lives in
this browser's IndexedDB (via the small [`idb`](https://github.com/jakearchibald/idb) wrapper).
Follows [`../spec/SPEC.md`](../spec/SPEC.md); scoring is a port of
[`../spec/reference/scoring.mjs`](../spec/reference/scoring.mjs) in `src/lib/scoring.ts`.

## Setup

Node 20+ (tested with Node 22).

```bash
cd web
npm install
```

No configuration. `VITE_DEMO=1` (set by the `*:demo` scripts) swaps the browser storage for in-memory sample data.

## Run

```bash
npm run dev         # data saved in this browser
npm run dev:demo    # demo mode: sample data, nothing is saved, "Demo data" badge in the top bar
```

The port comes from [DevPorts](../../devports/README.md) (`life-wheel-web`, and `life-wheel-web-demo` for the demo),
so it never collides with another dev server. Find it with `devports url life-wheel-web`. The browser keeps data
per address, so the app keeps its data as long as DevPorts gives it the same port (it reserves it).

## Your data

- Stored in IndexedDB (database `life-wheel`, stores `areas`, `checkIns`, `meta`) for the site's origin only.
  Another browser, profile or origin (e.g. `localhost:5173` vs `localhost:4173`) has its own separate data.
- The app asks the browser to keep the data persistent (`navigator.storage.persist()`) after the first write;
  without that, a browser may evict site data under heavy storage pressure. Clearing site data deletes it.
- **Data** screen (icon in the Wheel header, route `/data`): export, import, erase, app version.
  - Export downloads `life-wheel-YYYY-MM-DD.json` in the shared format ([`../spec/export-format.md`](../spec/export-format.md)).
  - Import validates the file (exact messages from the spec), asks "Replace everything on this device with N areas and
    M check-ins from …?", then replaces all data in one IndexedDB transaction. Invalid files change nothing.
  - Erase asks you to type ERASE.
- Several open tabs stay in step: each change is announced on a `BroadcastChannel` and other tabs reload.
- Production builds carry a Content-Security-Policy with `connect-src 'none'`, so the page cannot make network
  requests. Fonts (Sora, Inter) are bundled from `@fontsource`, not loaded from Google Fonts.

## Test, typecheck, build

```bash
npm run typecheck   # tsc --noEmit, strict
npm test            # Vitest, see below
npm run build       # typecheck + production build into dist/
npm run build:demo  # same, in demo mode (useful for a public preview)
npm run preview     # serve dist/ locally
```

Tests (`test/`):

- `scoring.test.ts`: `src/lib/scoring.ts` against `../spec/scoring-cases.json` (read in place).
- `exportFormat.test.ts`: imports `../spec/export-example.json` in place (14 areas, 4 check-ins, overall scores
  5.41, 5.63, 5.84, 5.85), export → import → export is lossless, and every validation rule gives its exact message.
- `idbStore.test.ts`: the IndexedDB store on `fake-indexeddb` (save/edit, delete + undo restores the same record,
  archive + undo, import, erase, persistence across connections).

## Structure

```
src/
  lib/        types.ts (shapes and stored records), scoring.ts (spec section 3), records.ts (record helpers),
              exportFormat.ts (export file v1: build, validate, parse), format.ts (dates, display), config.ts
  data/       store.ts (DataStore interface), idbStore.ts (IndexedDB), demoStore.ts (in-memory sample data)
  state/      app.tsx (data, draft check-in, viewed check-in, wheel level), toast.tsx
  components/ Wheel.tsx (spec section 5), TrendChart.tsx, Crumbs, Importance, Confirm, icons
  screens/    Wheel, CheckIn, History, Areas, Data
test/
```

Routes: `/` Wheel, `/check-in`, `/history` (`?view=trends` for Trends), `/history/:id`, `/areas`, `/data`.

## Deploy

Any static host works. Build with `npm run build` and publish `dist/`. The host only serves files; it never sees
anyone's data.

- The app uses client-side routes, so the host must serve `index.html` for unknown paths (SPA fallback).
  `public/_redirects` does this for Netlify and Cloudflare Pages; on Vercel add a rewrite of `/(.*)` to
  `/index.html`; on GitHub Pages copy `index.html` to `404.html`.
- Data is tied to the origin: moving the app to a new domain starts empty there. Export on the old one, import on the new.
