# Life Wheel: product and engineering spec

The web, iOS and Android apps follow this document. Where the apps differ, they differ only in
platform conventions (navigation chrome, system controls, fonts), never in data or arithmetic.

## 1. What the app does

You rate the areas of your life at check-ins. Each check-in records, for every area:

- **score**, 0 to 10: how it is going. Only rated on bottom-level areas (areas with no sub-areas).
- **importance**, 0 to 5: how much it matters right now. Rated on bottom-level areas (those without
  sub-areas); a parent's importance is worked out from its sub-areas, never asked for.
  0 means "does not count right now" and drops the area (and its branch) out of every average.

Areas form a tree of any depth. A parent's score is the importance-weighted average of its
children. The app ranks the bottom-level areas by **importance × (10 − score)** to show where to focus, and shows how score and
importance change over time.

## 2. Data (on the device)

There is no account, sign-in or server. Each app keeps its data on the device:

| App | Storage | Across devices |
|---|---|---|
| iOS | SwiftData | Optional iCloud sync (CloudKit private database) between the person's own Apple devices |
| Android | Room (SQLite) | Included in Android Auto Backup, so it is restored onto a new phone |
| Web | IndexedDB | None |

Moving data between platforms, or keeping a backup, is done with **Export / Import** of one JSON file
(section 2.1).

Stored records (each app's own schema, same fields):

| Record | Fields |
|---|---|
| Area | `id` (UUID string), `parentId` (null = top level), `name` (1–60 chars, trimmed), `sortOrder`, `defaultImportance` (0–5), `archivedAt` (null = active), `createdAt`, `updatedAt` |
| CheckIn | `id`, `date` ("YYYY-MM-DD"), `reflection` (≤ 5000 chars), `createdAt`, `updatedAt`, `items` |
| CheckIn item | `areaId`, `score` (0–10 or null), `importance` (0–5), `note` (≤ 1000 chars or null) |

Operations (each one atomic):

- **Save check-in** (new or edited): store one item per **active** area: `score` only for bottom-level
  areas (null for parents), `importance` for all (for parents, the worked-out value rounded; it is
  written for the file's sake and never read back), `note` only for top-level areas (null otherwise).
  Editing replaces the check-in's date, reflection and items; it keeps `id` and `createdAt`.
- **Delete check-in.** Undo restores the same record, with the same `id` and `createdAt`.
- **Add area** `{name, parentId, sortOrder = max sibling + 1, defaultImportance: 3}`. **Rename.**
  **Reorder**: swap `sortOrder` with the neighbouring sibling. Reject a parent that would create a cycle.
- **Remove area**: set `archivedAt` on the area and its whole subtree. Undo clears it on the same set.
  Archived areas are hidden everywhere but keep their history.
- **Erase all data** (from the Data screen, confirmed by typing ERASE).

### 2.1 Export file

Format: `spec/export-format.md`, example `spec/export-example.json`. Every app must import that
example, and must import its own export back with no loss (test both).

- **Export** writes `life-wheel-YYYY-MM-DD.json` (local date) through the platform's save/share sheet.
- **Import** reads a file, validates it, shows "Replace everything on this device with N areas and
  M check-ins from <exportedAt>?", and on confirm replaces all stored data in one transaction.
  Invalid files are rejected with a plain message saying what is wrong; nothing is changed.

### Shared in-memory shapes

Every app converts rows to these shapes before scoring (names in each language's own case style):

```
Area    { id, parentId|null, name, sortOrder, defaultImportance, archived: bool }
CheckIn { id, date "YYYY-MM-DD", createdAt, reflection, items: { [areaId]: { score|null, importance, note|null } } }
```

Dates are calendar dates: never convert `check_date` through UTC. "Today" is the device's local date.

## 3. Scoring (must match `spec/reference/scoring.mjs` exactly)

`spec/scoring-cases.json` holds test cases generated from the reference. Every app has a unit test
that loads that file (read it from the repo path, do not copy it) and checks every expected value
within `tolerance`. Regenerate with `node spec/reference/generate-cases.mjs` if the rules change.

Rules, in the order the reference applies them:

1. **Tree.** Use only non-archived areas, sorted by `sortOrder`, then `name`, then `id`. An area whose
   parent is missing or archived is treated as top level.
2. **Check-in order.** Sort by `date`, then `createdAt`. The *previous* check-in of `c` is the one
   immediately before it. A draft being edited compares with the check-in before the one it edits;
   a new draft compares with the latest saved check-in.
3. **importance(c, a)**: for a bottom-level area (no active children), `c.items[a].importance`, or
   `a.defaultImportance` if there is no item. For a parent, the plain mean of `importance(c, k)` over
   its children with importance > 0, or 0 if none (a parent's stored importance is never used).
   Not rounded: a parent can be 3.5.
4. **inherited(c, a)** = the first non-null stored score walking from `a` up through its ancestors
   (covers areas split into sub-areas after being rated). Null if none.
5. **live children** = children with importance > 0.
6. **score(c, a)**: no children at all → `inherited(c, a)`. Otherwise the importance-weighted mean of
   `score(c, k)` over live children `k` whose score is not null; if that weight is 0, the stored
   score of `a` itself (no inheritance), else null.
7. **overall(c)** = importance-weighted mean of top-level scores (importance > 0, score not null).
8. **leaves(c, a)** = wheel slices of `a`: walk live children recursively; each bottom-level area gets
   `share` = product of `importance(k) / sum(importance of live siblings)` along its path. Shares sum to 1.
9. **focus(c, prev, scope)**: one row per **bottom-level** area under `scope` (the whole tree when
   scope is null), at any depth, in tree order before sorting. A top-level area without children is
   its own row.
   - `branchId` = the area at the scope's level that holds it (its wedge on the wheel), or itself
   - `priority = importance × max(0, 10 − score)` (0 if score is null)
   - `scoreChange = score − score(prev)` and `importanceChange = importance − importance(prev)`
   - sort by priority desc, importance desc, then tree order
   - `hot` = the first `min(3, ceil(n / 3))` rows, plus every row whose priority equals the last of
     those (a tie at the cutoff is never split by tree order); only rows with priority > 0
   - `warm` = the next `min(3, ceil(n / 3))` rows after the hot ones, ties with the last of them
     included, only rows with priority > 0 and never a hot row; none when no row is hot. Hot is
     "work on this now", warm is "worth working on too".
   - With a scope, `hot` and `warm` are not recomputed among the scope's rows: each row keeps the
     flags it has in `focus(c, prev, null)`. Opening an area filters the list; it never makes an area
     that is fine next to everything else turn `acc` because it is the weakest of its siblings.
10. **insights(c, prev, scope)**, per area in the scope with a score:
    - `lowImportanceHighScore` when importance ≤ 2 and score ≥ 8
    - `importanceRoseScoreDidNot` when importance rose since `prev` and score ≤ previous score
11. **Display.** Area scores and a parent's importance: round to one decimal, drop a trailing ".0" (`6`, `5.1`, `3.5`). Overall and
    history scores: always one decimal (`5.6`). Show "–" for null.

## 4. Screens

Bottom tab bar with four tabs (web: a top bar with the same four, becoming a bottom bar under 700px):
**Wheel**, **Check-in**, **History**, **Areas**. The **Data** screen opens from an icon in the Wheel tab's header.

### Wheel (home)
- Header: overall score (large, one decimal) with change since previous (green +, `acc` −),
  "N check-ins", "N days since last check-in". Icon → Data.
- A level trail when drilled in: "All areas › Health & body › Sleep" (each part tappable).
- The wheel (section 5), square, as large as fits. Tapping a wedge that has sub-areas drills in.
- Under it: "Left off the wheel at importance 0: …" when relevant, and the legend: "Width =
  importance, fill = score · Previous" and "Focus now (magenta) · Worth working on too (gold)", the first swatch in `fine`.
- **Where to focus** (for the current level): headline "Next: **Consistent bedtime** (Health & body
  › Sleep), then Partner & love." Then ranked rows, one per bottom-level area: name, the path above
  it in small text ("Health & body › Sleep", omitted for a top-level area), "score ±change ·
  importance N ↑/↓", a bar (width = priority / max priority, `acc` if hot, `accSoft` if warm, `fine` otherwise). Every row
  shows; the list is never cut short. Tapping a row
  expands it to show "Importance 5 × (10 − 4) = 30". Tapping the path drills in to that wedge.
  Rows at importance 0 are faded with "Importance 0: not counted right now".
- **Worth noticing**, collapsed to one row "N things worth noticing ›" that expands in place, if any:
  - "**Fun & play** scores 9 at importance 1. Is it taking time from something that matters more?"
  - "**Partner & love** rose in importance (4 → 5) but its score hasn't followed (5 → 4)."
- Viewing an older check-in (from History) shows a banner "Viewing Oct 28, 2026 · Back to latest".
- Empty states: no areas → "Start with suggested areas" (creates the starter set below) or "Start
  from scratch" (goes to Areas). Areas but no check-ins → wheel outline and "Do your first check-in".

### Check-in
A stepper: **one top-level area per step**, then a **Review** step. Every step fits on one phone screen.
- Header: "New check-in" / "Edit check-in" (· "Unsaved" when edited), the area name (large), its live
  calculated score, a thin progress bar, and a "2 of 8 ⌄" button that opens a jump list of all
  top-level areas with their current scores plus "Review and save".
- Body: the area's subtree. Bottom-level areas are compact rows: name, an "Importance N" chip, the
  score number, and a 0–10 slider below. Parents inside the subtree are group headers (collapse
  chevron, live score, and "importance 3.5" in small text with no chip) with children indented ~12px
  per level and a thin left rule. A top-level area without sub-areas has its importance chip under
  the header; one with sub-areas shows "Importance 4, from its sub-areas" there instead.
- **Importance chip:** tapping it reveals the 0–5 segmented control for that row only; picking a value
  closes it. A row at importance 0 is dimmed.
- **Note:** "+ Add note" reveals the note field for the top-level area; shown open if a note exists.
- Back / Next bar pinned above the tab bar. Next on the last area goes to Review.
- **Review:** date picker (default today), overall score of the draft vs the previous check-in, the
  areas whose score, or for bottom-level areas importance, changed, with deltas (tap one to jump to its step), the reflection
  ("What changed since last time? What one thing will you do before the next check-in?"),
  "Save check-in" (primary) and "Discard changes" when edited.
- Values start from the latest check-in (scores and importance), or 5 and the area's default
  importance when there is none. A bottom-level area with no stored score uses `inherited`.
  The draft survives changing steps and tabs.
- Saving switches to the Wheel tab showing the new check-in and a toast "Check-in saved".
- Wide screens: a centered ~560px column; the live wheel may sit beside it.

### History
- Segmented control: **Check-ins** | **Trends**.
- Check-ins: newest first. Row: overall (large), date, reflection excerpt (2 lines). Tap → detail:
  the wheel for that check-in, its notes and reflection, "Show on wheel", "Edit", "Delete" (with
  undo toast that restores the same record).
- Trends: one small chart per area at the current level (same level trail as Wheel, tap a card
  with sub-areas to drill in). Solid `pet` line = score (0–10), dashed ink line = importance × 2
  (so 5 reaches the top; for a parent, its worked-out importance). x = date. Card header: name,
  latest "6 · importance 4".

### Areas
- One line of hint: "Tap a name to rename. Use ⋯ to add sub-areas, move or remove."
- A compact tree, one ~48px row per area: disclosure chevron when it has sub-areas (collapsed by
  default), name (tap to rename inline), "N sub-areas", and a "⋯" button opening a menu: **Add
  sub-area**, **Move up**, **Move down** (within siblings; disabled when not possible), **Remove**
  (confirm when it has sub-areas: "Remove Health & body and its 5 sub-areas? Past check-ins keep their
  history."; toast with Undo). Adding a sub-area expands its parent and focuses the new name.
- "Add area" at the bottom. New areas get the name field focused.

### Data
- Where data lives, in one sentence for the platform ("Stored on this iPhone and synced with iCloud." /
  "Stored on this phone and included in Android backups." / "Stored in this browser only. Export a
  file to keep a backup.").
- iOS only: an "iCloud sync" switch (on by default when iCloud is available; takes effect on next launch).
- **Export data**, **Import data** (section 2.1), with the date of the last export.
- **Erase all data** (destructive, confirm by typing ERASE).
- App version.

### Starter areas ("Start with suggested areas")
Top level, with default importance: Health & body (sub-areas Sleep 5, Movement 4, Food 3, so 4),
Work & career 4, Money 3, Partner & love 4, Family & friends 4, Fun & play 2, Growth & learning 3,
Home & surroundings 2.

## 5. The wheel

Drawn for one level (the scope's children), at the check-in being viewed (or the live draft).

- Size: square; `R = min(W/2 − labelRoom, H/2 − 30)`, at least 70; inner hole `r0 = 0.25 R`.
  `labelRoom` = 128 (wide), 100 (narrow and ≤ 4 wedges), 56 (narrow, more wedges). Narrow = width < 520.
- Radius for a score `v`: `r0 + (R − r0) × v / 10`. Grid circles at 2, 4, 6, 8, 10 in `line` colour.
- Wedges: areas at importance > 0, clockwise from 12 o'clock, angle ∝ importance. Gap at each
  wedge edge: `min(0.025 rad, 8% of span)`.
- Each wedge: a full-radius background sector (`pet` at 7% opacity), then one filled sector per leaf
  slice (angle ∝ share, small gap `min(0.007 rad, 12% of slice)` between slices), radius by the
  leaf's score. Fill `fine`, `acc` if that slice's bottom-level area is hot (so a hot sub-area shows
  as one magenta slice inside a teal wedge), or `accSoft` if it is warm. Labels use `acc` for hot only.
- Previous check-in: thin arc (`ink`, 40% opacity) across the wedge at the previous score.
- Label outside at the mid-angle, `R + 10` away: name (wrapped by word onto up to two lines; "…" only when a single word or a third line would not fit) and score in bold
  (`acc` if any hot row has this wedge as its `branchId`). Anchor start/middle/end by side.
- Centre: circle in background colour, overall (or the scope area's score) with one decimal, "weighted" under it.
- Animation: wedges grow from 30% scale on first appearance (0.7 s), off with reduced motion.

## 6. Look

| Token | Light | Dark | Use |
|---|---|---|---|
| bg | #FFFFFF | #10121A | screens |
| ink | #171A24 | #E9ECF5 | text |
| mut | #5B6174 | #9CA3B7 | secondary text |
| line | #E2E5ED | #272B39 | rules, borders |
| pane | #F4F5F9 | #171A25 | cards, inputs |
| pet | #0C4767 | #6FA8D2 | navy: primary buttons, links, sliders, tab bar (never the wheel's fill) |
| fine | #28A9C3 | #5CC6DB | teal: wheel fill and bars for an area that is fine (fills only, never text) |
| acc | #C247A5 | #E07CC6 | magenta: "focus now" fills, names and scores; negative change |
| accSoft | #E1AA14 | #F0C04A | gold: "worth working on too" (fills and bars only, never text) |
| up | #1D7A46 | #5FD08F | positive change |

Type: web uses Sora (headings, numbers) and Inter (text) from Google Fonts. iOS and Android use the
system fonts (SF Pro, Roboto) with the same size steps: 34 big number, 28 screen title, 20 section,
16 body, 13 small. Corner radius 14 for cards, 10 for buttons. Touch targets ≥ 44 pt / 48 dp.
Follow the system's light/dark setting.

## 7. Privacy

Nothing leaves the device except through the person's own iCloud (iOS, if enabled), Android backup,
or a file they export. No analytics, no network calls, no third-party SDKs. App Store privacy label:
"Data Not Collected"; Play Store data safety: no data collected or shared.
