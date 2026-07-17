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
    private let id: EventHotKeyID
    private static var counter: UInt32 = 0

    /// `keyCode` is a Carbon virtual key (e.g. `kVK_ANSI_Z`); `modifiers` combines
    /// Carbon masks (`controlKey`, `optionKey`, `cmdKey`, `shiftKey`).
    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action
        HotKey.counter += 1
        self.id = EventHotKeyID(signature: OSType(0x53434D5A), id: HotKey.counter) // 'SCMZ'

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let ptr = Unmanaged.passUnretained(self).toOpaque()
        // Multiple HotKey instances install handlers on the same target; Carbon
        // dispatches them LIFO and `noErr` stops the chain. Handle only OUR id
        // and pass everything else along, or concurrent hotkeys steal each
        // other's events (e.g. the record combo firing the zoom action).
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            var pressedID = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil,
                                        MemoryLayout<EventHotKeyID>.size, nil, &pressedID)
            guard err == noErr,
                  pressedID.signature == hotKey.id.signature,
                  pressedID.id == hotKey.id.id else {
                return OSStatus(eventNotHandledErr)
            }
            hotKey.action()
            return noErr
        }, 1, &spec, ptr, &handlerRef)
        guard installed == noErr else { return nil }

        let status = RegisterEventHotKey(keyCode, modifiers, id,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return nil }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
