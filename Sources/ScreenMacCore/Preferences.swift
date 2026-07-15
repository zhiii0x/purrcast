import Foundation
import Combine
import AppKit
import Carbon.HIToolbox

/// A global-hotkey combination in Carbon terms (virtual key code + modifier mask).
struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultRecord = HotKeyCombo(keyCode: UInt32(kVK_ANSI_R),
                                           carbonModifiers: UInt32(optionKey | cmdKey))
    static let defaultManualZoom = HotKeyCombo(keyCode: UInt32(kVK_ANSI_Z),
                                               carbonModifiers: UInt32(controlKey | optionKey))

    /// "⌃⌥⇧⌘R" — symbol order follows the macOS convention.
    var display: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey)  != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey)   != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey)     != 0 { s += "⌘" }
        return s + Self.keyName(for: keyCode)
    }

    static func carbonFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var c: UInt32 = 0
        if flags.contains(.control) { c |= UInt32(controlKey) }
        if flags.contains(.option)  { c |= UInt32(optionKey) }
        if flags.contains(.shift)   { c |= UInt32(shiftKey) }
        if flags.contains(.command) { c |= UInt32(cmdKey) }
        return c
    }

    static func keyName(for keyCode: UInt32) -> String {
        let names: [UInt32: String] = [
            UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
            UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
            UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
            UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
            UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
            UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
            UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
            UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
            UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
            UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
            UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
            UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
            UInt32(kVK_ANSI_9): "9",
            UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥"
        ]
        return names[keyCode] ?? "key\(keyCode)"
    }
}

/// UI language preference. `.system` resolves via the user's preferred languages.
enum AppLanguage: String, CaseIterable {
    case system, zh, en
}

/// Single source of truth for every user setting. Values persist to UserDefaults
/// immediately (didSet) and are observable from SwiftUI via @Published.
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let defaults: UserDefaults
    private enum K {
        static let fps = "fps"
        static let systemAudio = "captureSystemAudio"
        static let microphone = "captureMicrophone"
        static let zoomScale = "zoomScale"
        static let zoomHold = "zoomHold"
        static let zoomSmoothing = "zoomSmoothing"
        static let recordHotKey = "recordHotKey"
        static let manualZoomHotKey = "manualZoomHotKey"
        static let language = "language"
        static let saveDirectory = "saveDirectory"
        static let showPanelAfterStop = "showPanelAfterStop"
    }

    @Published var fps: Int { didSet { defaults.set(fps, forKey: K.fps) } }
    @Published var captureSystemAudio: Bool { didSet { defaults.set(captureSystemAudio, forKey: K.systemAudio) } }
    @Published var captureMicrophone: Bool { didSet { defaults.set(captureMicrophone, forKey: K.microphone) } }
    @Published var zoomScale: Double { didSet { defaults.set(zoomScale, forKey: K.zoomScale) } }
    @Published var zoomHold: Double { didSet { defaults.set(zoomHold, forKey: K.zoomHold) } }
    @Published var zoomSmoothing: Double { didSet { defaults.set(zoomSmoothing, forKey: K.zoomSmoothing) } }
    @Published var recordHotKey: HotKeyCombo { didSet { saveCombo(recordHotKey, K.recordHotKey) } }
    @Published var manualZoomHotKey: HotKeyCombo { didSet { saveCombo(manualZoomHotKey, K.manualZoomHotKey) } }
    @Published var language: AppLanguage { didSet { defaults.set(language.rawValue, forKey: K.language) } }
    @Published var saveDirectoryPath: String? { didSet { defaults.set(saveDirectoryPath, forKey: K.saveDirectory) } }
    @Published var showPanelAfterStop: Bool { didSet { defaults.set(showPanelAfterStop, forKey: K.showPanelAfterStop) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fps = defaults.object(forKey: K.fps) as? Int ?? 60
        captureSystemAudio = defaults.object(forKey: K.systemAudio) as? Bool ?? true
        captureMicrophone = defaults.object(forKey: K.microphone) as? Bool ?? true
        zoomScale = defaults.object(forKey: K.zoomScale) as? Double ?? 1.6
        zoomHold = defaults.object(forKey: K.zoomHold) as? Double ?? 1.8
        zoomSmoothing = defaults.object(forKey: K.zoomSmoothing) as? Double ?? 0.16
        recordHotKey = Self.loadCombo(defaults, K.recordHotKey) ?? .defaultRecord
        manualZoomHotKey = Self.loadCombo(defaults, K.manualZoomHotKey) ?? .defaultManualZoom
        language = AppLanguage(rawValue: defaults.string(forKey: K.language) ?? "") ?? .system
        saveDirectoryPath = defaults.string(forKey: K.saveDirectory)
        showPanelAfterStop = defaults.object(forKey: K.showPanelAfterStop) as? Bool ?? true
    }

    /// Effective output folder — defaults to ~/Movies/ScreenMac.
    var resolvedSaveDirectory: URL {
        if let p = saveDirectoryPath, !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
        }
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return movies.appendingPathComponent("ScreenMac", isDirectory: true)
    }

    func resetZoomDefaults() {
        zoomScale = 1.6
        zoomHold = 1.8
        zoomSmoothing = 0.16
    }

    private static func loadCombo(_ d: UserDefaults, _ key: String) -> HotKeyCombo? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotKeyCombo.self, from: data)
    }

    private func saveCombo(_ combo: HotKeyCombo, _ key: String) {
        defaults.set(try? JSONEncoder().encode(combo), forKey: key)
    }
}
