// swift-tools-version:6.0
import PackageDescription

// Counter Check core without screens and without the Firebase SDK:
//   CCCore   — schedule card, strict card matcher, prices in cents, totals check, route H2, cloud request,
//              privacy (header lines, VIN), grouping of Apple Vision text into sheet lines;
//   CCDevice — the on-device step for Apple Foundation Models (@Generable answer, instructions).
// Firebase AI Logic glue lives in ../CCFirebase. Tests read the same shared/fixtures as web/core.
let package = Package(
    name: "CounterCheckCore",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "CCCore", targets: ["CCCore"]),
        .library(name: "CCDevice", targets: ["CCDevice"]),
    ],
    targets: [
        .target(name: "CCCore"),
        .target(name: "CCDevice", dependencies: ["CCCore"]),
        .testTarget(name: "CCCoreTests", dependencies: ["CCCore"]),
        .testTarget(name: "CCDeviceTests", dependencies: ["CCDevice", "CCCore"]),
    ]
)
