// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScreenMac",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "ScreenMac",
            path: "Sources/ScreenMac",
            swiftSettings: [
                // Keep the concurrency checker relaxed for the MVP; the
                // ScreenCaptureKit + AVAssetWriter pipeline uses callback queues
                // that we synchronise manually.
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
