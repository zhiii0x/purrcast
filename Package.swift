// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScreenMac",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "ScreenMacCore",
            path: "Sources/ScreenMacCore",
            resources: [
                // Pixel-art tabby cat menu-bar icons (idle / recording).
                .copy("Resources/menubar-idle.png"),
                .copy("Resources/menubar-recording.png")
            ],
            swiftSettings: [
                // Keep the concurrency checker relaxed for the MVP; the
                // ScreenCaptureKit + AVAssetWriter pipeline uses callback queues
                // that we synchronise manually.
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "ScreenMac",
            dependencies: ["ScreenMacCore"],
            path: "Sources/ScreenMac",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ScreenMacCoreTests",
            dependencies: ["ScreenMacCore"],
            path: "Tests/ScreenMacCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
