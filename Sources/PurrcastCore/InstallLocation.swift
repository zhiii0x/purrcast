import AppKit
import Foundation

/// Gatekeeper **App Translocation** guard.
///
/// When a quarantined app (anything downloaded — a DMG, a zip, AirDrop) is
/// launched from somewhere the Finder didn't install it, macOS runs it from a
/// read-only copy at
/// `/private/var/folders/…/AppTranslocation/<random-uuid>/d/Purrcast.app`.
///
/// That path is regenerated on every launch, so the Screen Recording grant the
/// user just made in System Settings never matches the *next* launch: Purrcast
/// asks for permission forever and nothing the user does in System Settings
/// sticks. The only cure is to run from a real install location, so detect the
/// state and offer to move the bundle into /Applications.
public enum InstallLocation {

    // MARK: - Detection

    /// True when the running bundle is a randomised, read-only translocated copy.
    /// Either signal is enough. A real install path never contains
    /// `/AppTranslocation/`, so the path backstop can't produce a false positive,
    /// and keeping it live means an unexpected `false` from Security.framework
    /// can't silently disable the guard.
    public static var isTranslocated: Bool {
        if secIsTranslocated(Bundle.main.bundleURL as CFURL) == true { return true }
        return looksTranslocated(path: Bundle.main.bundlePath)
    }

    /// Path-shape fallback for `isTranslocated`, kept pure for tests.
    public static func looksTranslocated(path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }

    /// Where the user's real copy lives (inside the DMG, ~/Downloads, …).
    /// `nil` when we aren't translocated or the original can't be resolved.
    public static var originalBundleURL: URL? {
        guard isTranslocated else { return nil }
        return secOriginalPath(Bundle.main.bundleURL as CFURL)
    }

    // MARK: - Installing

    /// Pure: where `bundleURL` would land inside `applications`.
    public static func destination(for bundleURL: URL, applications: URL) -> URL {
        applications.appendingPathComponent(bundleURL.lastPathComponent)
    }

    public static var applicationsDirectory: URL {
        URL(fileURLWithPath: "/Applications", isDirectory: true)
    }

    public enum InstallOutcome {
        /// A copy was already installed; nothing was overwritten.
        case alreadyInstalled(URL)
        case installed(URL)
    }

    public enum InstallError: LocalizedError {
        case noSource
        case copyFailed(String)

        public var errorDescription: String? {
            switch self {
            case .noSource: return "Could not locate the original Purrcast bundle."
            case .copyFailed(let why): return why
            }
        }
    }

    /// Copy the *original* (non-translocated) bundle into /Applications and strip
    /// the quarantine flag so the next launch is neither translocated nor
    /// re-prompted. Never overwrites an existing install — an app deleting a
    /// copy of itself the user may have deliberately kept is not ours to decide.
    public static func installToApplications() throws -> InstallOutcome {
        guard let source = originalBundleURL ?? (isTranslocated ? nil : Bundle.main.bundleURL) else {
            throw InstallError.noSource
        }
        return try install(source: source,
                           destination: destination(for: Bundle.main.bundleURL,
                                                    applications: applicationsDirectory))
    }

    /// Copy-if-absent, kept free of `Bundle.main` so it is testable.
    static func install(source: URL, destination dest: URL) throws -> InstallOutcome {
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { return .alreadyInstalled(dest) }
        do {
            try fm.copyItem(at: source, to: dest)
        } catch {
            throw InstallError.copyFailed(error.localizedDescription)
        }
        stripQuarantine(at: dest)
        return .installed(dest)
    }

    /// Replace an existing /Applications copy with this one — only ever on an
    /// explicit "replace" from the user. The old bundle goes to the Trash rather
    /// than being deleted, so a mistake stays recoverable.
    public static func replaceInApplications() throws -> URL {
        guard let source = originalBundleURL ?? (isTranslocated ? nil : Bundle.main.bundleURL) else {
            throw InstallError.noSource
        }
        return try replace(source: source,
                           destination: destination(for: Bundle.main.bundleURL,
                                                    applications: applicationsDirectory))
    }

    static func replace(source: URL, destination dest: URL) throws -> URL {
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: dest.path) {
                try fm.trashItem(at: dest, resultingItemURL: nil)
            }
            try fm.copyItem(at: source, to: dest)
        } catch {
            throw InstallError.copyFailed(error.localizedDescription)
        }
        stripQuarantine(at: dest)
        return dest
    }

    /// `xattr -dr` over the installed bundle. Best-effort: a leftover quarantine
    /// flag costs one extra "downloaded from the internet" prompt, not a failure.
    private static func stripQuarantine(at url: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        p.arguments = ["-dr", "com.apple.quarantine", url.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    // MARK: - Security.framework (SecTranslocate is C-only, resolve by symbol)

    private typealias IsTranslocatedFn = @convention(c)
        (CFURL, UnsafeMutablePointer<Bool>?, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Bool
    private typealias OriginalPathFn = @convention(c)
        (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    private static let securityHandle: UnsafeMutableRawPointer? =
        dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW)

    private static func secIsTranslocated(_ url: CFURL) -> Bool? {
        guard let sym = dlsym(securityHandle, "SecTranslocateIsTranslocatedURL") else { return nil }
        let fn = unsafeBitCast(sym, to: IsTranslocatedFn.self)
        var out = false
        guard fn(url, &out, nil) else { return nil }
        return out
    }

    private static func secOriginalPath(_ url: CFURL) -> URL? {
        guard let sym = dlsym(securityHandle, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        let fn = unsafeBitCast(sym, to: OriginalPathFn.self)
        guard let created = fn(url, nil) else { return nil }
        return (created.takeRetainedValue() as URL)
    }
}

// MARK: - Launch-time prompt

@MainActor
enum InstallLocationPrompt {

    /// Shown once per launch, before anything else touches Screen Recording.
    /// Returns `true` when the app is relaunching from /Applications (the caller
    /// should stop setting up).
    @discardableResult
    static func runIfNeeded() -> Bool {
        // Debug hook: force the dialogs open on a normally-installed build so the
        // copy can be reviewed without staging a quarantined download.
        let forced = ProcessInfo.processInfo.environment["PURRCAST_FORCE_INSTALL_PROMPT"] != nil
        guard forced || InstallLocation.isTranslocated else { return false }
        NSLog("[Purrcast] running translocated from \(Bundle.main.bundlePath) — permissions cannot persist")

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L10n.t(.installMoveTitle)
        alert.informativeText = L10n.t(.installMoveBody)
        alert.addButton(withTitle: L10n.t(.installMoveAction))
        alert.addButton(withTitle: L10n.t(.installMoveLater))
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        do {
            switch try InstallLocation.installToApplications() {
            case .installed(let url):
                Relaunch.perform(bundlePath: url.path)
                return true

            case .alreadyInstalled(let url):
                // Could be an older Purrcast the user is trying to update, so
                // let them choose instead of silently relaunching the old one.
                let existing = NSAlert()
                existing.alertStyle = .informational
                existing.messageText = L10n.t(.installExistsTitle)
                existing.informativeText = L10n.t(.installExistsBody)
                existing.addButton(withTitle: L10n.t(.installReplace))
                existing.addButton(withTitle: L10n.t(.installOpenExisting))
                let target = existing.runModal() == .alertFirstButtonReturn
                    ? try InstallLocation.replaceInApplications()
                    : url
                Relaunch.perform(bundlePath: target.path)
                return true
            }
        } catch {
            let fail = NSAlert()
            fail.alertStyle = .warning
            fail.messageText = L10n.t(.installMoveFailed)
            fail.informativeText = error.localizedDescription
            fail.addButton(withTitle: L10n.t(.ok))
            fail.runModal()
            // Leave the user in the DMG/Downloads copy rather than dropping them
            // into a half-installed state; the Finder can finish the job.
            NSWorkspace.shared.activateFileViewerSelecting(
                [InstallLocation.originalBundleURL ?? Bundle.main.bundleURL])
            return false
        }
    }
}
