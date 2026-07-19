import ScreenCaptureKit
import AppKit

/// Wraps the system content-sharing picker so the user can choose a single
/// window or application to record. Returns the resulting SCContentFilter.
@MainActor
final class WindowPicker: NSObject, SCContentSharingPickerObserver {

    private var completion: ((SCContentFilter?) -> Void)?

    func pick(_ completion: @escaping (SCContentFilter?) -> Void) {
        self.completion = completion

        let picker = SCContentSharingPicker.shared
        picker.add(self)

        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow, .singleApplication]
        picker.defaultConfiguration = config
        picker.isActive = true
        NSApp.activate(ignoringOtherApps: true)
        picker.present()
    }

    private func done(_ filter: SCContentFilter?) {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        completion?(filter)
        completion = nil
    }

    // MARK: - SCContentSharingPickerObserver
    // Observer callbacks arrive on the picker daemon's XPC queue, NOT the main
    // thread — and in Swift 5 language mode the @MainActor annotation is not
    // enforced at runtime for @objc protocol thunks. Anything downstream that
    // touches AppKit (countdown NSPanel, status item) would crash, so hop to
    // the main thread explicitly before continuing.

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                          didUpdateWith filter: SCContentFilter,
                                          for stream: SCStream?) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.done(filter) } }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                          didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.done(nil) } }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.done(nil) } }
    }
}
