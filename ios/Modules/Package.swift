// swift-tools-version: 6.2
import PackageDescription

// Same approachable-concurrency features as the app targets, but without default
// MainActor isolation: modules hold UI-independent logic.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "Modules",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "Units", targets: ["Units"]),
        .library(name: "Diary", targets: ["Diary"]),
        .library(name: "Recognition", targets: ["Recognition"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "Units",
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(name: "UnitsTests", dependencies: ["Units"], swiftSettings: swiftSettings),
        .target(
            name: "Diary",
            dependencies: ["Units", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: swiftSettings
        ),
        .testTarget(name: "DiaryTests", dependencies: ["Diary"], swiftSettings: swiftSettings),
        .target(
            name: "Recognition",
            dependencies: ["Diary", "Units"],
            swiftSettings: swiftSettings
        ),
        .testTarget(name: "RecognitionTests", dependencies: ["Recognition"], swiftSettings: swiftSettings),
    ]
)
