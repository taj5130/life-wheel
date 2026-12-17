# Contributing to Life Wheel

Thanks for wanting to help. Life Wheel is free and open source, and I (Tyler) maintain it and publish it
to the App Store.

## Reporting a bug or suggesting an idea

[Open an issue](https://github.com/taj5130/life-wheel/issues/new/choose). For a bug, say what you did,
what you expected and what happened, and which app (iPhone, web or Android) and version. A screenshot
helps a lot.

## Pull requests

1. For anything bigger than a small fix, open an issue first so we can agree on the approach.
2. Keep a pull request to one change. Match the code style around it.
3. Run the tests for the app you changed:
   - iPhone core: `cd ios/LifeWheelCore && swift test`
   - Web: `cd web && npm test`
   - Android: `cd android && ./gradlew test`
4. If you change a scoring rule, change it in `spec/` first: update `spec/SPEC.md` and
   `spec/reference/scoring.mjs`, run `node spec/reference/generate-cases.mjs`, and make every app's
   tests pass against the new cases.
5. UI changes: add a before/after screenshot to the pull request.

The iPhone project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen): edit
`ios/project.yml`, then run `xcodegen generate` in `ios/`. Don't commit the `.xcodeproj`. Copy
`ios/Config/Local.example.xcconfig` to `Local.xcconfig` and set your own team and bundle ID to run it on
a device.

I review every pull request and ship the good ones in the next update.
