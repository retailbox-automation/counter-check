// swift-tools-version:6.0
import PackageDescription

// Firebase glue for Counter Check: Firebase AI Logic for the on-device step (Apple Foundation Models through
// `.systemModel()`) and the cloud step (Gemini with the measured JSON schema), App Check (debug provider in
// development), Remote Config with defaults from code. Pinned to Firebase Apple SDK 12.19.3, the line with
// on-device Apple Foundation Models for iOS 26 (same pin as our other #BuildHybridAI apps).
let package = Package(
    name: "CCFirebase",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [.library(name: "CCFirebase", targets: ["CCFirebase"])],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk", exact: "12.19.3"),
        .package(path: "../CounterCheckCore"),
    ],
    targets: [
        .target(name: "CCFirebase", dependencies: [
            .product(name: "FirebaseAILogic", package: "firebase-ios-sdk"),
            .product(name: "FirebaseAppCheck", package: "firebase-ios-sdk"),
            .product(name: "FirebaseRemoteConfig", package: "firebase-ios-sdk"),
            .product(name: "CCCore", package: "CounterCheckCore"),
            .product(name: "CCDevice", package: "CounterCheckCore"),
        ]),
        .testTarget(name: "CCFirebaseTests", dependencies: ["CCFirebase"]),
    ]
)
