// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Purrcast",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "PurrcastCore",
            path: "Sources/PurrcastCore",
            resources: [
                // Pixel-art tabby cat menu-bar icons (idle / recording).
                .copy("Resources/menubar-idle.png"),
                .copy("Resources/menubar-recording.png"),
                // Full-size cat art for the onboarding tour.
                .copy("Resources/cat-idle-large.png"),
                .copy("Resources/cat-recording-large.png")
            ],
            swiftSettings: [
                // Keep the concurrency checker relaxed for the MVP; the
                // ScreenCaptureKit + AVAssetWriter pipeline uses callback queues
                // that we synchronise manually.
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "Purrcast",
            dependencies: ["PurrcastCore"],
            path: "Sources/Purrcast",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "PurrcastCoreTests",
            dependencies: ["PurrcastCore"],
            path: "Tests/PurrcastCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
