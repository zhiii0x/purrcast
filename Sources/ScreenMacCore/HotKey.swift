import Carbon.HIToolbox
import AppKit

/// A single system-wide hotkey via Carbon `RegisterEventHotKey`. Unlike an
/// `NSEvent` global key monitor, this needs no Accessibility / Input-Monitoring
/// permission, and it fires no matter which app is focused — exactly what we want
/// for dropping a zoom marker mid-recording.
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void
    private static var counter: UInt32 = 0

    /// `keyCode` is a Carbon virtual key (e.g. `kVK_ANSI_Z`); `modifiers` combines
    /// Carbon masks (`controlKey`, `optionKey`, `cmdKey`, `shiftKey`).
    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let ptr = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return noErr
        }, 1, &spec, ptr, &handlerRef)
        guard installed == noErr else { return nil }

        HotKey.counter += 1
        let id = EventHotKeyID(signature: OSType(0x53434D5A), id: HotKey.counter) // 'SCMZ'
        let status = RegisterEventHotKey(keyCode, modifiers, id,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return nil }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
