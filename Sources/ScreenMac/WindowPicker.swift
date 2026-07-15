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

    func contentSharingPicker(_ picker: SCContentSharingPicker,
                              didUpdateWith filter: SCContentFilter,
                              for stream: SCStream?) {
        done(filter)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker,
                              didCancelFor stream: SCStream?) {
        done(nil)
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        done(nil)
    }
}
