import Testing
import Foundation
@testable import PurrcastCore

@Test func detectsTranslocatedPathShape() {
    let real = "/private/var/folders/2w/xyz/T/AppTranslocation/9F1C-4A/d/Purrcast.app"
    #expect(InstallLocation.looksTranslocated(path: real))
}

@Test func normalInstallPathsAreNotTranslocated() {
    #expect(!InstallLocation.looksTranslocated(path: "/Applications/Purrcast.app"))
    #expect(!InstallLocation.looksTranslocated(path: "/Users/me/Downloads/Purrcast.app"))
    #expect(!InstallLocation.looksTranslocated(path: "/Volumes/Purrcast/Purrcast.app"))
}

@Test func destinationKeepsBundleName() {
    let dest = InstallLocation.destination(
        for: URL(fileURLWithPath: "/Volumes/Purrcast/Purrcast.app"),
        applications: URL(fileURLWithPath: "/Applications"))
    #expect(dest.path == "/Applications/Purrcast.app")
}

/// The running test bundle is not a downloaded app, so this must stay false —
/// a true here would mean the detector fires on ordinary installs.
@Test func testHostIsNotTranslocated() {
    #expect(!InstallLocation.isTranslocated)
    #expect(InstallLocation.originalBundleURL == nil)
}

private func makeBundle(_ url: URL, marker: String) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: url.appendingPathComponent("Contents"),
                           withIntermediateDirectories: true)
    try Data(marker.utf8).write(to: url.appendingPathComponent("Contents/marker"))
}

@Test func installCopiesBundleToDestination() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("purrcast-install-\(UUID().uuidString)")
    let apps = root.appendingPathComponent("Applications")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let source = root.appendingPathComponent("Purrcast.app")
    try makeBundle(source, marker: "source")
    let dest = InstallLocation.destination(for: source, applications: apps)

    let outcome = try InstallLocation.install(source: source, destination: dest)
    guard case .installed(let url) = outcome else {
        Issue.record("expected .installed, got \(outcome)"); return
    }
    #expect(url == dest)
    #expect(try String(contentsOf: dest.appendingPathComponent("Contents/marker"),
                       encoding: .utf8) == "source")
}

/// An existing install is reported, never clobbered — the user may have kept it
/// deliberately, and silently replacing an app bundle is not ours to decide.
@Test func installNeverOverwritesAnExistingCopy() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("purrcast-install-\(UUID().uuidString)")
    let apps = root.appendingPathComponent("Applications")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let source = root.appendingPathComponent("Purrcast.app")
    try makeBundle(source, marker: "source")
    let dest = InstallLocation.destination(for: source, applications: apps)
    try makeBundle(dest, marker: "already-here")

    let outcome = try InstallLocation.install(source: source, destination: dest)
    guard case .alreadyInstalled(let url) = outcome else {
        Issue.record("expected .alreadyInstalled, got \(outcome)"); return
    }
    #expect(url == dest)
    #expect(try String(contentsOf: dest.appendingPathComponent("Contents/marker"),
                       encoding: .utf8) == "already-here")
}

/// Replace is the explicit "I downloaded an update" path: the new bundle wins
/// and the old one is recoverable from the Trash, never hard-deleted.
@Test func replaceSwapsInTheNewBundle() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("purrcast-replace-\(UUID().uuidString)")
    let apps = root.appendingPathComponent("Applications")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let source = root.appendingPathComponent("Purrcast.app")
    try makeBundle(source, marker: "new-version")
    let dest = InstallLocation.destination(for: source, applications: apps)
    try makeBundle(dest, marker: "old-version")

    let result = try InstallLocation.replace(source: source, destination: dest)
    #expect(result == dest)
    #expect(try String(contentsOf: dest.appendingPathComponent("Contents/marker"),
                       encoding: .utf8) == "new-version")
}
