# Life Wheel for iPhone

SwiftUI app (iOS 17+) that follows [`../spec/SPEC.md`](../spec/SPEC.md). It is local-first: no account,
no server, no network calls. Data lives on the device in SwiftData, with optional iCloud sync
(CloudKit private database) between your own Apple devices. Export / Import of one JSON file
([`../spec/export-format.md`](../spec/export-format.md)) moves data between devices and platforms and
serves as a backup.

Scoring and the export file live in a small Foundation-only Swift package, `LifeWheelCore`, tested
against the shared [`../spec/scoring-cases.json`](../spec/scoring-cases.json) and
[`../spec/export-example.json`](../spec/export-example.json).

## Layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec for the `LifeWheel` app target. The `.xcodeproj` is generated, not committed. |
| `Config/Base.xcconfig` | Build settings (team, bundle id, `ICLOUD_SYNC`); optionally includes `Local.xcconfig`. |
| `Config/Local.example.xcconfig` | Template for your own settings (copy to `Local.xcconfig`, gitignored). |
| `LifeWheelCore/` | Swift package: models, scoring (port of `spec/reference/scoring.mjs`), display formatting, check-in drafts, wheel geometry, and the export file (writing, reading, validation). Tests in `Tests/`. |
| `LifeWheel/App` | App entry, `AppModel` (`@Observable` app state), config, colour and type tokens. |
| `LifeWheel/Data` | `Backend` protocol, `LocalBackend` (SwiftData, optional CloudKit), in-memory `DemoBackend`. |
| `LifeWheel/App.entitlements` | The App Group shared with the widget; used when `ICLOUD_SYNC = NO` (the App Store build). |
| `LifeWheel/iCloud.entitlements` | iCloud (CloudKit) and push entitlements, used only when `ICLOUD_SYNC = YES`. |
| `LifeWheel/Views` | Wheel, Check-in, History (+ Trends), Areas, Data. |

## Prerequisites

- macOS with **Xcode 16 or later** (the views rely on `View` being main-actor isolated, as it is in the iOS 18 SDK; deployment target stays iOS 17).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- An Apple ID signed in to Xcode. A free one is enough unless you want iCloud sync.

## Generate, build, run

```bash
cd ios
xcodegen generate        # writes LifeWheel.xcodeproj and LifeWheel/Info.plist
open LifeWheel.xcodeproj
```

Pick the `LifeWheel` scheme (your data, stored on the device) or `LifeWheelDemo` (in-memory sample data,
nothing saved), choose an iPhone or simulator, Run. The app opens straight on the Wheel tab.

To run on your own iPhone, choose your team under Signing & Capabilities (or set `DEVELOPMENT_TEAM`
in `Config/Local.xcconfig`, see below). With a free Apple ID the bundle id `com.lifewheel.app` may
already be taken; set your own `LIFEWHEEL_BUNDLE_ID`. Apps signed with a free Apple ID expire after
7 days and must be re-run from Xcode; the data stays on the phone as long as the app isn't deleted.

Re-run `xcodegen generate` after adding or removing source files, or after editing `project.yml`.

### Personal settings

```bash
cd ios
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

`Config/Local.xcconfig` is gitignored and optional. It can set `DEVELOPMENT_TEAM`,
`LIFEWHEEL_BUNDLE_ID` and `ICLOUD_SYNC`. (An old `Config/Secrets.xcconfig` from the Supabase version is
no longer read and can be deleted.)

## Where data lives

- `LocalBackend` keeps two SwiftData models, `AreaRecord` and `CheckInRecord` (a check-in's items are
  stored inside it as JSON, so a check-in is always saved and synced as one record), in
  `Application Support/LifeWheel.store`. Timestamps are kept as the export file's ISO 8601 strings, so
  export and import are lossless.
- Each operation (save check-in, delete, add area, archive a branch, import, erase…) runs on the main
  context and ends with a single `save()`, or a rollback on error.
- The models are CloudKit-compatible: every property optional or defaulted, no unique constraints,
  no relationships. Ids are ordinary fields; if a sync ever produces a duplicate record, the most
  recently updated one wins when loading.
- Demo mode (`DEMO` launch argument, used by the `LifeWheelDemo` scheme, and in Xcode previews) uses
  `DemoBackend` instead: seeded sample data in memory, nothing saved.

## iCloud sync

Off by default in the build, so the app builds and runs with a free Apple ID. **iCloud sync needs a
paid Apple Developer Program membership**: free (Personal Team) accounts cannot sign apps with the
iCloud / CloudKit entitlement.

To turn it on:

1. In `Config/Local.xcconfig` set
   ```
   DEVELOPMENT_TEAM = ABCDE12345           // your paid team
   LIFEWHEEL_BUNDLE_ID = com.yourname.lifewheel
   ICLOUD_SYNC = YES
   ```
   `ICLOUD_SYNC = YES` makes the build sign the app with `LifeWheel/iCloud.entitlements` (CloudKit with
   container `iCloud.<bundle id>`, plus `aps-environment` for the silent pushes CloudKit uses) and puts
   `LifeWheelICloudSync = YES` in Info.plist, which the app reads at launch. Also add
   `UIBackgroundModes: [remote-notification]` under the app's `info` in `project.yml` (see the note
   there), so changes arrive while the app is closed.
2. `xcodegen generate`, open the project, and build once. With automatic signing Xcode registers the
   App ID's iCloud and Push capabilities and creates the container `iCloud.<bundle id>`. If it does
   not, open Signing & Capabilities → iCloud, tick CloudKit and the container (create it with "+"
   if needed).
3. Run on a device signed in to iCloud. On the Data screen the "iCloud sync" switch is on by default;
   switching it off (or on) takes effect the next time the app is opened. The data stays in the same
   on-device store either way.
4. Before shipping a build to TestFlight / the App Store, deploy the CloudKit schema from the
   development to the production environment in the CloudKit Console (Schema → Deploy Schema Changes).
   Records sync only between builds that use the same environment.

If the CloudKit store cannot be opened, the app falls back to the on-device store without sync.

## Widget

`LifeWheelWidget` (Home Screen small, medium and large; Lock Screen rectangular and circular)
shows the wheel of the latest check-in and the areas to focus on. The medium and large sizes list
every area; widgets can't scroll, so up and down arrows (an App Intent, iOS 17) page through the
list, and each size remembers its page in the App Group. Whenever the app loads or changes
its data it writes the areas and the last two check-ins to `widget.json` in the App Group
`group.<bundle id>` (`Shared/WidgetSnapshot.swift`) and asks WidgetKit to redraw; the widget works
everything out with LifeWheelCore, as the app does. `Shared/` (theme, wheel drawing, snapshot) is
compiled into both targets.

The App Group must be registered with Apple once before a device build will sign: open the project
in Xcode, and under Signing & Capabilities for **LifeWheel** and for **LifeWheelWidget** add
**App Groups** and tick `group.<your bundle id>`. Simulator builds need no registration.
Opening the app with the `DEMO` argument writes demo data to the widget until the next normal launch.

Colours picked in the app (Data › Colours) are kept in the App Group too, so the widget uses them.

## Export / Import / Erase (Data screen)

Open it with the drive icon in the Wheel tab's header.

- **Export data** writes `life-wheel-YYYY-MM-DD.json` (local date) through the system's save sheet,
  in the exact format of `spec/export-format.md` (same text as JavaScript's
  `JSON.stringify(file, null, 2)` plus a newline).
- **Import data** picks a `.json` file, validates it (`ExportCodec.decode` in `LifeWheelCore`), and
  on a problem shows the exact message from the spec, changing nothing. Otherwise it asks "Replace
  everything on this device with N areas and M check-ins from <date>?" and replaces all data in one
  transaction.
- **Erase all data** is enabled once you type ERASE.

## Tests

The tests read `../spec/scoring-cases.json` and `../spec/export-example.json` in place (via
`#filePath`), so they must run from a checkout of the whole repository:

```bash
cd ios/LifeWheelCore
swift test
```

They check every expected scoring value in the case file (check-in order, overall, every area's score,
wheel slices, focus rows, insights) within its `tolerance`; formatting, drafts and wheel hit testing;
and the export file: the example imports as 14 areas and 4 check-ins with overall scores 5.41, 5.63,
5.84, 5.85; a round trip is lossless (and reproduces the example byte for byte); each validation rule
fails with its exact message. The package is Foundation-only, so it should also run on Linux with a
Swift 5.9+ toolchain.

## App Store

Everything the store listing needs is in [`../appstore/listing.md`](../appstore/listing.md), with
6.9-inch screenshots in `../appstore/screenshots-6.9/`. The privacy policy and support page are
`../docs/privacy.html` and `../docs/index.html`, served by GitHub Pages. To make a build:

```bash
cd ios
xcodegen generate
xcodebuild -scheme LifeWheel -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/LifeWheel.xcarchive -allowProvisioningUpdates archive
open build/LifeWheel.xcarchive      # Xcode Organizer: Distribute App, App Store Connect, Upload
```

Raise `CURRENT_PROJECT_VERSION` in `project.yml` before each upload; App Store Connect refuses a
build number it has already seen.

## Privacy

No analytics, no third-party SDKs, no network calls. Data leaves the device only through the person's
own iCloud (when enabled) or a file they export. App Store privacy label: "Data Not Collected".

## Unverified

The app and widget build with Xcode 16 and run in the simulator and on an iPhone (December 2026).
Not yet looked at closely:

1. **SwiftData + CloudKit details**: `ModelConfiguration(_:schema:isStoredInMemoryOnly:allowsSave:cloudKitDatabase:)`
   with `.private(...)` / `.none`, the `@Model` classes, and whether CloudKit accepts the schema at
   runtime (watch the console for "CloudKit integration requires…" errors on first launch with sync on).
2. **The widget's page arrows** have been drawn but not yet pressed on a Home Screen.
3. **`fileExporter` / `fileImporter`** placement (they sit on different views of the Data sheet, to avoid
   the one-presentation-per-view problem) and whether the exporter adds ".json" to the default name.
4. **Concurrency diagnostics.** The project builds in Swift 5 language mode (`SWIFT_VERSION: 5.0`).
   `LocalBackend` is `@unchecked Sendable` and does all store work inside `MainActor.run`. Some
   `Sendable` / main-actor warnings are possible with newer SDKs; none should be errors in Swift 5 mode.
5. **SwiftUI details** that vary by SDK: `AttributedString` attributes used in `Text`/`Canvas`,
   `accessibilityChildren` on the wheel, Swift Charts modifiers in `TrendsView`.
6. Layout on small screens and with the largest Dynamic Type sizes has not been looked at.
