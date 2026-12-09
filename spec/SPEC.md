# Life Wheel: product and engineering spec

The web, iOS and Android apps follow this document. Where the apps differ, they differ only in
platform conventions (navigation chrome, system controls, fonts), never in data or arithmetic.

## 1. What the app does

You rate the areas of your life at check-ins. Each check-in records, for every area:

- **score**, 0 to 10: how it is going. Only rated on bottom-level areas (areas with no sub-areas).
- **importance**, 0 to 5: how much it matters right now. Rated on every area, at every level.
  0 means "does not count right now" and drops the area (and its branch) out of every average.

Areas form a tree of any depth. A parent's score is the importance-weighted average of its
children. The app ranks where to focus by **importance × (10 − score)** and shows how score and
importance change over time.

## 2. Data (Supabase)

Schema: `supabase/migrations/20261209000000_init.sql`. Row level security: each user sees only
their own rows. Tests: `supabase/tests` (`npm test`).

| Table | Columns the apps use |
|---|---|
| `areas` | `id`, `parent_id` (null = top level), `name`, `sort_order`, `default_importance` (0–5), `archived_at` |
| `check_ins` | `id`, `check_date` (date), `reflection`, `created_at` |
| `check_in_items` | `check_in_id`, `area_id`, `score` (0–10 or null), `importance` (0–5), `note` |

Never send `user_id`: the database fills it from the session.

Calls:

- Load: `select` all `areas` (including archived, filter in the app) and all `check_ins` with
  `check_in_items` embedded (`check_ins?select=*,check_in_items(*)`), ordered by `check_date, created_at`.
- Save a check-in (new or edited): `rpc('save_check_in', {p_id, p_date, p_reflection, p_items})`
  where `p_items` is `[{area_id, score, importance, note}]`. Send one item per **active** area:
  `score` only for bottom-level areas (null for parents), `importance` for all,
  `note` only for top-level areas (null otherwise). Returns the check-in id.
- Delete a check-in: `delete from check_ins where id = …` (items cascade).
- Add area: insert `{name, parent_id, sort_order, default_importance: 3}`. `sort_order` = max sibling + 1.
- Rename: update `name`. Reorder: update `sort_order` of the two swapped siblings.
- Remove area: `rpc('set_area_archived', {p_id, p_archived: true})` archives the whole branch.
  Undo calls it again with `false`. Archived areas are hidden everywhere but keep their history.
- Delete account: `rpc('delete_my_account')`, then sign out. Required by the App Store.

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
3. **importance(c, a)** = `c.items[a].importance`, or `a.defaultImportance` if there is no item.
4. **inherited(c, a)** = the first non-null stored score walking from `a` up through its ancestors
   (covers areas split into sub-areas after being rated). Null if none.
5. **live children** = children with importance > 0.
6. **score(c, a)**: no children at all → `inherited(c, a)`. Otherwise the importance-weighted mean of
   `score(c, k)` over live children `k` whose score is not null; if that weight is 0, the stored
   score of `a` itself (no inheritance), else null.
7. **overall(c)** = importance-weighted mean of top-level scores (importance > 0, score not null).
8. **leaves(c, a)** = wheel slices of `a`: walk live children recursively; each bottom-level area gets
   `share` = product of `importance(k) / sum(importance of live siblings)` along its path. Shares sum to 1.
9. **focus(c, prev, scope)**, for the children of `scope` (or the top level when scope is null):
   - `priority = importance × max(0, 10 − score)` (0 if score is null)
   - `drag` (only if the row has live children): among its leaves with a score, the one with the
     largest `share × (10 − score)` that is > 0
   - `scoreChange = score − score(prev)` and `importanceChange = importance − importance(prev)`
   - sort by priority desc, importance desc, then tree order
   - `hot` = the first `min(3, ceil(n / 3))` rows, if their priority > 0
10. **insights(c, prev, scope)**, per area in the scope with a score:
    - `lowImportanceHighScore` when importance ≤ 2 and score ≥ 8
    - `importanceRoseScoreDidNot` when importance rose since `prev` and score ≤ previous score
11. **Display.** Area scores: round to one decimal, drop a trailing ".0" (`6`, `5.1`). Overall and
    history scores: always one decimal (`5.6`). Show "–" for null.

## 4. Screens

Bottom tab bar with four tabs (web: a top bar with the same four, becoming a bottom bar under 700px):
**Wheel**, **Check-in**, **History**, **Areas**. Account settings open from a person icon in the
Wheel tab's header.

### Sign in (shown when signed out)
- App name and one line: "Rate the areas of your life and see where to focus."
- Continue with Apple, Continue with Google (full-width buttons, platform-standard styling).
- Divider "or use email".
- Email field. Then two paths:
  - **Email me a code**: sends a one-time code (`signInWithOtp`, `shouldCreateUser: true`). Next
    screen: 6-digit code field, "Verify", "Resend code" (disabled for 60 s), "Use a different email".
  - **Use a password**: password field, "Sign in" and "Create account". Create account shows
    "Check your email to confirm" if Supabase requires confirmation. "Forgot password?" sends a reset
    email; the reset link opens the app (or web `/reset`) where a new password is set.
- Errors in plain words under the field ("That code is wrong or has expired.").

### Wheel (home)
- Header: overall score (large, one decimal) with change since previous (green +, coral −),
  "N check-ins", "N days since last check-in". Person icon → Account.
- A level trail when drilled in: "All areas › Health & body › Sleep" (each part tappable).
- The wheel (section 5), square, as large as fits. Tapping a wedge that has sub-areas drills in.
- Under it: "Left off the wheel at importance 0: …" when relevant, and a one-line legend.
- **Where to focus** (for the current level): headline "Next: **Partner & love** (mostly sleep ›
  consistent bedtime), then Health & body." Then ranked rows: name (tappable with "›" if it has
  sub-areas), "score ±change · importance N ↑/↓", a bar (width = priority / max priority, coral if
  hot, blue otherwise), "Importance 5 × (10 − 4) = 30", and for parents the child scores with the
  drag branch highlighted plus "Deepest drag: Sleep › Consistent bedtime 4" when deeper than one level.
  Rows at importance 0 are faded with "Importance 0: not counted right now".
- **Worth noticing** card with the insights, if any:
  - "**Fun & play** scores 9 at importance 1. Is it taking time from something that matters more?"
  - "**Partner & love** rose in importance (4 → 5) but its score hasn't followed (5 → 4)."
- Viewing an older check-in (from History) shows a banner "Viewing Oct 28, 2026 · Back to latest".
- Empty states: no areas → "Start with suggested areas" (creates the starter set below) or "Start
  from scratch" (goes to Areas). Areas but no check-ins → wheel outline and "Do your first check-in".

### Check-in
- Title "New check-in" or "Edit check-in", date picker (default today).
- A small sticky summary at the top: overall score of the draft and its change.
- The area tree, one card per top-level area. Each area row: name; for bottom-level areas a 0–10
  slider with the value shown; for parents the computed score (updates live); then a 0–5 importance
  segmented control labelled "Importance". Sub-areas are indented with a thin left rule.
  Branches collapse/expand (chevron); all start expanded. A top-level card ends with an optional note.
- Values start from the latest check-in (scores and importance), or 5 and the area's default
  importance when there is none. A bottom-level area with no stored score uses `inherited`.
- Reflection text area: "What changed since last time? What one thing will you do before the next check-in?"
- "Save check-in" (primary). "Discard changes" when edited. Saving switches to the Wheel tab
  showing the new check-in and a toast "Check-in saved".

### History
- Segmented control: **Check-ins** | **Trends**.
- Check-ins: newest first. Row: overall (large), date, reflection excerpt (2 lines). Tap → detail:
  the wheel for that check-in, its notes and reflection, "Show on wheel", "Edit", "Delete" (with
  undo toast: re-save the deleted check-in through `save_check_in` with its old values).
- Trends: one small chart per area at the current level (same level trail as Wheel, tap a card
  with sub-areas to drill in). Solid blue line = score (0–10), dashed ink line = importance × 2
  (so 5 reaches the top). x = date. Card header: name, latest "6 · importance 4".

### Areas
- The tree with indentation. Each row: name (tap to rename inline), "Add sub-area", move up / move
  down (within siblings), "Remove" (confirm when it has sub-areas: "Remove Health & body and its 5
  sub-areas? Past check-ins keep their history."), toast with Undo.
- "Add area" at the bottom. New areas get the name field focused.
- Hint: "Importance is rated at each check-in. Add sub-areas, as deep as you like, to rate an area in
  more detail; its score becomes their importance-weighted average."

### Account
- Signed-in email, provider.
- Change password (email accounts), Sign out, Delete account (confirm by typing DELETE; explains it
  permanently deletes all areas and check-ins).

### Starter areas ("Start with suggested areas")
Top level, with default importance: Health & body 5 (sub-areas Sleep 5, Movement 4, Food 3),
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
  leaf's score. Fill `pet`, or `acc` if the wedge's area is hot.
- Previous check-in: thin arc (`ink`, 40% opacity) across the wedge at the previous score.
- Label outside at the mid-angle, `R + 10` away: name (truncated with "…" to fit) and score in bold
  (coral if hot). Anchor start/middle/end by side.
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
| pet | #2643C4 | #7B93FF | wheel fill, primary buttons, sliders |
| acc | #E0451F | #FF7A57 | focus highlights, negative change |
| up | #1D7A46 | #5FD08F | positive change |

Type: web uses Sora (headings, numbers) and Inter (text) from Google Fonts. iOS and Android use the
system fonts (SF Pro, Roboto) with the same size steps: 34 big number, 28 screen title, 20 section,
16 body, 13 small. Corner radius 14 for cards, 10 for buttons. Touch targets ≥ 44 pt / 48 dp.
Follow the system's light/dark setting.

## 7. Auth configuration (all apps)

- Supabase URL and anon key come from config that is not committed (see each app's README).
- Redirect URL for mobile auth: `lifewheel://auth-callback`. Web: `<site>/auth/callback` and `<site>/reset`.
- Apple: iOS uses native Sign in with Apple (`AuthenticationServices`) and `signInWithIdToken`
  with a hashed nonce. Android and web use Supabase's Apple OAuth flow in the browser.
- Google: iOS and web use Supabase's Google OAuth flow (browser / `ASWebAuthenticationSession`).
  Android uses Credential Manager (native Google sign-in) with `signInWithIdToken`.
- Sessions persist across launches (Keychain on iOS, encrypted storage on Android, localStorage on web).
