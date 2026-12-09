// swift-tools-version:5.9
// Models, scoring and wheel geometry for Life Wheel. Foundation only, so it builds and tests on
// macOS and Linux with `swift test`, and the iOS app links it as a local package.
import PackageDescription

let package = Package(
    name: "LifeWheelCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "LifeWheelCore", targets: ["LifeWheelCore"]),
    ],
    targets: [
        .target(name: "LifeWheelCore"),
        .testTarget(name: "LifeWheelCoreTests", dependencies: ["LifeWheelCore"]),
    ]
)
