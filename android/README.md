# Life Wheel for Android

Kotlin + Jetpack Compose (Material 3), single activity, Navigation Compose with a bottom bar
(Wheel / Check-in / History / Areas; Data opens from the icon in the Wheel tab's header).

A personal, local-first app: no account, no server, no network permission. Areas and check-ins live
in a Room (SQLite) database on the phone, which Android Auto Backup includes, so they come back on a
new phone. Export / Import of one JSON file ([`../spec/export-format.md`](../spec/export-format.md))
moves data between devices and platforms.
Package and application id: `com.lifewheel.app`. minSdk 26, compile/target SDK 35.

It follows [`../spec/SPEC.md`](../spec/SPEC.md). Scoring is a pure Kotlin port of
[`../spec/reference/scoring.mjs`](../spec/reference/scoring.mjs) and is checked against
[`../spec/scoring-cases.json`](../spec/scoring-cases.json) on every test run.

## Prerequisites

- JDK 17 or newer (the build targets Java 17; JDK 21 works).
- Android SDK with platform 35 and build-tools 35.0.0 (Android Studio installs these).
- Nothing else: `./gradlew` downloads Gradle 8.14.3.

## Configure

`local.properties` (gitignored; see `local.properties.example`) needs only `sdk.dir`, which Android
Studio writes. Optional keys, also accepted as `-PKEY=value` or environment variables:

| Key | What |
|---|---|
| `DEMO` | `true` to run on built-in sample data kept in memory (nothing is stored). |
| `RELEASE_*` | Release signing, see below. |

## Data and backup

- Database: `life-wheel.db` (Room, `data/room/Database.kt`), schema history in `app/schemas/`.
  Bump the version and add a migration for any schema change; never ship a destructive migration.
- Auto Backup: `android:allowBackup="true"` with `res/xml/data_extraction_rules.xml` (Android 12+,
  cloud backup and device transfer) and `res/xml/backup_rules.xml` (Android 11 and lower), both
  including only the `database` domain. Test with `adb shell bmgr backupnow com.lifewheel.app`,
  then uninstall and reinstall the app (Android restores the backup at install).
- Data screen: Export writes `life-wheel-YYYY-MM-DD.json` through the system file picker
  (`ACTION_CREATE_DOCUMENT`); Import reads one (`ACTION_OPEN_DOCUMENT`), validates it, asks
  "Replace everything on this device with N areas and M check-ins from <exportedAt>?" and replaces
  everything in one transaction. Erase all data asks you to type ERASE.

## Build, run, test

```bash
cd android
./gradlew assembleDebug                 # app/build/outputs/apk/debug/app-debug.apk
./gradlew installDebug                  # onto a connected device or emulator
./gradlew testDebugUnitTest             # scoring, export format, Room, view-model and screenshot tests (render only)
./gradlew recordRoborazziDebug          # also writes screenshots to app/build/outputs/roborazzi/
./gradlew assembleDebug -PDEMO=true     # demo build with sample data
```

Tests:

- `scoring/ScoringCasesTest` reads `spec/scoring-cases.json` straight from the repository (it walks
  up from the module directory; the Gradle test task also passes the repo root) and checks overall,
  scores, slices, focus rows (order, priority, hot, drag, changes) and insights within `tolerance`.
- `backup/ExportFormatTest` (plain JVM) imports `spec/export-example.json` in place (14 areas,
  4 check-ins, overall 5.41 / 5.63 / 5.84 / 5.85), checks that exporting it again gives the same
  bytes, that a round trip is lossless, and every validation rule's exact message.
- `data/RoomRepositoryTest` runs the Room repository on Robolectric's SQLite: import / export,
  edit keeps id and createdAt, delete + undo restores the same record, archive + undo touch the
  same set, erase.
- `ui/AppViewModelTest` runs check-in, edit, delete + undo, area, import, export and erase flows
  against the in-memory demo repository (Robolectric).
- `screenshots/ScreenshotTest` renders wheel (top level, scrolled focus list, drilled into Sleep),
  check-in, history list and detail, trends, areas, the Data screen (plus import confirmation,
  rejected file and erase confirmation) and the two empty states, in light and dark, at Pixel 7
  size, with Roborazzi on Robolectric (native graphics).

Robolectric's Android 15 runtime jar is downloaded by Gradle (configuration `robolectricSdk`, from
Google's Maven Central mirror because repo1.maven.org rate-limits that large file) and tests run
Robolectric offline against it.

## Code map

```
app/src/main/java/com/lifewheel/app/
  scoring/Scoring.kt          pure Kotlin scoring (no Android imports) + display formatting
  backup/Records.kt           stored records (Area, CheckIn, item) and tree / date ordering, pure Kotlin
  backup/ExportFormat.kt      export file v1: writer and validating reader, pure Kotlin
  data/Repository.kt          LifeWheelRepository (spec section 2 operations), starter areas
  data/RoomRepository.kt      the on-device implementation
  data/room/Database.kt       Room entities, DAO (one transaction per operation), database
  data/DemoRepository.kt      in-memory data (DEMO flag, tests)
  ui/AppViewModel.kt          app state (StateFlow): data, draft check-in, wheel level, import, messages
  ui/wheel/WheelCanvas.kt     the wheel (Canvas, spec section 5) with angle/radius hit-testing
  ui/...                      screens: wheel, check-in, history + trends, areas, data
```

## Release

1. Create an upload key (`keytool -genkeypair -v -keystore release.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000`)
   and keep it out of git (`*.jks` is ignored).
2. In `local.properties` (or as `-P`/environment variables) set `RELEASE_STORE_FILE` (relative to
   `android/`), `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS`, `RELEASE_KEY_PASSWORD`.
3. `./gradlew bundleRelease` → `app/build/outputs/bundle/release/app-release.aab`. Play data
   safety: no data collected or shared.
4. Bump `versionCode` / `versionName` in `app/build.gradle.kts` for each upload.

Minification is off. If you turn on R8 (`isMinifyEnabled = true`), test the release build,
including an export and an import.

## Known limits

- On phones the wheel follows the spec's label room (56 dp with more than four wedges), so long
  side labels are truncated ("Wo… 7"); the focus list below the wheel shows full names, and the
  wheel's accessibility description lists every area with its score.
- Auto Backup and the system file pickers were not exercised on a device here; they are covered
  only by the unit tests around them.
