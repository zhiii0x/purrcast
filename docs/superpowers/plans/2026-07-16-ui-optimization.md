# ScreenMac UI 優化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 ScreenMac 的 NSMenu 介面換成 CleanShot 式自訂面板 + 設定視窗 + 自訂實心圓潤 icon + 雙語,錄影管線不動。

**Architecture:** 程式碼重構為 `ScreenMacCore` library(可測試)+ 薄殼 executable。`Preferences`(UserDefaults + ObservableObject)是唯一設定源;面板用無邊框 NSPanel 掛 SwiftUI(NSHostingView);狀態列圖示兩態 + 錄影計時;全域快捷鍵沿用既有 Carbon `HotKey` 類別。

**Tech Stack:** Swift 6 toolchain(v5 language mode)、SwiftPM、AppKit + SwiftUI、ScreenCaptureKit(不動)、swift-testing(`import Testing`)。

**Spec:** `docs/superpowers/specs/2026-07-15-ui-optimization-design.md`

**注意:** 專案目前**不是 git repo**,Task 1 先 `git init`。所有 UI 文案不寫死字串,一律走 `L10n`。

---

## File Structure(全貌)

```
Package.swift                          # 改:三個 target(core lib / executable / tests)
Sources/ScreenMac/main.swift           # 改:薄殼,只呼叫 AppMain.run()
Sources/ScreenMacCore/                 # 既有檔案全部搬進來(git mv)
  AppMain.swift                        # 新:原 main.swift 的 CLI + AppDelegate + 全域快捷鍵
  Preferences.swift                    # 新:設定唯一來源 + HotKeyCombo
  L10n.swift                           # 新:雙語字串表
  Icons.swift                          # 新:程式碼繪製 icon 工廠
  PanelView.swift                      # 新:SwiftUI 面板內容 + PanelModel
  PanelController.swift                # 新:無邊框 NSPanel 生命週期
  SettingsView.swift                   # 新:設定視窗(含 ShortcutRecorderField)
  MenuBarController.swift              # 改寫:兩態圖示+計時,點擊開面板/停止
  RecordingEngine.swift                # 改:讀 Preferences、recordingStartDate
  ZoomRenderer.swift                   # 改:讀 Preferences、onProgress
  (HotKey/ClickLogger/RegionSelector/WindowPicker 不動,只搬位置)
Tests/ScreenMacCoreTests/
  PreferencesTests.swift               # 新
  L10nTests.swift                      # 新
  IconsTests.swift                     # 新
```

---

### Task 1: git init + .gitignore

**Files:**
- Create: `.gitignore`

- [ ] **Step 1: 建立 .gitignore**

```gitignore
.build/
build/
.superpowers/
.DS_Store
```

- [ ] **Step 2: init 並提交現狀**

```bash
cd /path/to/Purrcast
git init -b main
git add -A
git commit -m "chore: initial commit (v0.1 MVP, pre-UI-rework)

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

Expected: `git log --oneline` 顯示一筆 commit。

---

### Task 2: 重構為 Core library + 薄殼 executable + 測試 target

**Files:**
- Modify: `Package.swift`
- Create: `Sources/ScreenMacCore/AppMain.swift`(內容來自 main.swift)
- Modify: `Sources/ScreenMac/main.swift`(改為兩行)
- Move: `Sources/ScreenMac/*.swift`(除 main.swift)→ `Sources/ScreenMacCore/`
- Create: `Tests/ScreenMacCoreTests/SmokeTests.swift`

- [ ] **Step 1: 搬移檔案**

```bash
mkdir -p Sources/ScreenMacCore Tests/ScreenMacCoreTests
for f in MenuBarController RecordingEngine ZoomRenderer ClickLogger RegionSelector WindowPicker HotKey; do
  git mv "Sources/ScreenMac/$f.swift" "Sources/ScreenMacCore/$f.swift"
done
```

- [ ] **Step 2: 改寫 Package.swift(完整取代)**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScreenMac",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "ScreenMacCore",
            path: "Sources/ScreenMacCore",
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
```

- [ ] **Step 3: 建立 `Sources/ScreenMacCore/AppMain.swift`**

把原 `main.swift` 的全部邏輯搬進 public 入口(executable 只看得到 `AppMain`,其餘型別維持 internal 供測試 `@testable import`):

```swift
import AppKit
import CoreGraphics

/// Public entry point — the executable target calls only this.
public enum AppMain {
    private static var delegate: AppDelegate?

    public static func run() {
        // CLI mode: `ScreenMac --check-permission` prints the current Screen
        // Recording grant state and exits.
        if CommandLine.arguments.contains("--check-permission") {
            let ok = CGPreflightScreenCaptureAccess()
            let line = "ScreenRecordingGranted=\(ok)\n"
            if let oidx = CommandLine.arguments.firstIndex(of: "--out"),
               oidx + 1 < CommandLine.arguments.count {
                try? line.write(toFile: CommandLine.arguments[oidx + 1],
                                atomically: true, encoding: .utf8)
            }
            FileHandle.standardOutput.write(Data(line.utf8))
            exit(ok ? 0 : 1)
        }

        // CLI mode: `ScreenMac --zoom <path.mov>` renders the auto-zoom version
        // and exits without launching the menu-bar UI.
        if let idx = CommandLine.arguments.firstIndex(of: "--zoom"),
           idx + 1 < CommandLine.arguments.count {
            let url = URL(fileURLWithPath: CommandLine.arguments[idx + 1])
            let sema = DispatchSemaphore(value: 0)
            var exitCode: Int32 = 0
            Task {
                do {
                    let out = try await ZoomRenderer.render(recording: url)
                    FileHandle.standardOutput.write(Data("OK \(out.path)\n".utf8))
                } catch {
                    FileHandle.standardError.write(Data("ERROR \(error.localizedDescription)\n".utf8))
                    exitCode = 1
                }
                sema.signal()
            }
            sema.wait()
            exit(exitCode)
        }

        let app = NSApplication.shared
        let d = AppDelegate()
        delegate = d
        app.delegate = d
        app.setActivationPolicy(.accessory)   // status-bar accessory, no Dock presence
        app.run()
    }
}

// Menu-bar-only app: no Dock icon, no main window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menuBar = MenuBarController()
        self.menuBar = menuBar

        if ProcessInfo.processInfo.environment["SCREENMAC_AUTOSTART"] != nil {
            NSLog("[ScreenMac] AUTOSTART — record for 8s then finalize and quit")
            let region = ProcessInfo.processInfo.environment["SCREENMAC_REGION"]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if let region, let rect = Self.parseRect(region) {
                    menuBar.debugStartRegion(rect)
                } else {
                    menuBar.triggerStartForDebug()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 9.0) {
                menuBar.stopIfRecording {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// Parse "x,y,w,h" into a CGRect (AppKit points).
    static func parseRect(_ s: String) -> CGRect? {
        let p = s.split(separator: ",").compactMap { Double($0) }
        guard p.count == 4 else { return nil }
        return CGRect(x: p[0], y: p[1], width: p[2], height: p[3])
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // Finalize any in-progress recording before quitting so we never leave a
    // moov-less (unplayable) .mov behind.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let menuBar, menuBar.isRecording else { return .terminateNow }
        NSLog("[ScreenMac] terminating while recording — finalizing file first")
        menuBar.stopIfRecording {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
```

- [ ] **Step 4: 改寫 `Sources/ScreenMac/main.swift`(完整取代)**

```swift
import ScreenMacCore

AppMain.run()
```

- [ ] **Step 5: 建立冒煙測試 `Tests/ScreenMacCoreTests/SmokeTests.swift`**

```swift
import Testing
@testable import ScreenMacCore

@Test func coreModuleLinks() {
    #expect(AppDelegate.parseRect("1,2,3,4") == CGRect(x: 1, y: 2, width: 3, height: 4))
    #expect(AppDelegate.parseRect("bogus") == nil)
}
```

- [ ] **Step 6: 建置 + 測試 + bundle 驗證**

```bash
swift build && swift test && ./Scripts/bundle.sh
```

Expected: build/test 通過(1 test passed),bundle.sh 產出 `build/ScreenMac.app` 且簽名步驟照舊完成。

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "refactor: split into ScreenMacCore library + thin executable, add test target

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: Preferences + HotKeyCombo(TDD)

**Files:**
- Create: `Sources/ScreenMacCore/Preferences.swift`
- Test: `Tests/ScreenMacCoreTests/PreferencesTests.swift`

- [ ] **Step 1: 寫失敗測試**

```swift
import Testing
import Foundation
import Carbon.HIToolbox
@testable import ScreenMacCore

@Test func preferencesDefaults() {
    let name = "test-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: name) }
    let p = Preferences(defaults: UserDefaults(suiteName: name)!)
    #expect(p.fps == 60)
    #expect(p.captureSystemAudio)
    #expect(p.captureMicrophone)
    #expect(p.zoomScale == 1.6)
    #expect(p.zoomHold == 1.8)
    #expect(p.zoomSmoothing == 0.16)
    #expect(p.recordHotKey == .defaultRecord)
    #expect(p.manualZoomHotKey == .defaultManualZoom)
    #expect(p.language == .system)
    #expect(p.showPanelAfterStop)
    #expect(p.resolvedSaveDirectory.path.hasSuffix("Movies/ScreenMac"))
}

@Test func preferencesRoundTrip() {
    let name = "test-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: name) }
    let p1 = Preferences(defaults: UserDefaults(suiteName: name)!)
    p1.fps = 30
    p1.captureMicrophone = false
    p1.zoomScale = 2.0
    p1.language = .zh
    p1.saveDirectoryPath = "/tmp/caps"
    p1.showPanelAfterStop = false
    p1.recordHotKey = HotKeyCombo(keyCode: UInt32(kVK_ANSI_S),
                                  carbonModifiers: UInt32(cmdKey | shiftKey))
    let p2 = Preferences(defaults: UserDefaults(suiteName: name)!)
    #expect(p2.fps == 30)
    #expect(!p2.captureMicrophone)
    #expect(p2.zoomScale == 2.0)
    #expect(p2.language == .zh)
    #expect(p2.saveDirectoryPath == "/tmp/caps")
    #expect(p2.resolvedSaveDirectory.path == "/tmp/caps")
    #expect(!p2.showPanelAfterStop)
    #expect(p2.recordHotKey.keyCode == UInt32(kVK_ANSI_S))
}

@Test func resetZoomDefaults() {
    let name = "test-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: name) }
    let p = Preferences(defaults: UserDefaults(suiteName: name)!)
    p.zoomScale = 2.5; p.zoomHold = 3.0; p.zoomSmoothing = 0.3
    p.resetZoomDefaults()
    #expect(p.zoomScale == 1.6 && p.zoomHold == 1.8 && p.zoomSmoothing == 0.16)
}

@Test func hotKeyComboDisplay() {
    #expect(HotKeyCombo.defaultRecord.display == "⌥⌘R")
    #expect(HotKeyCombo.defaultManualZoom.display == "⌃⌥Z")
    let all = HotKeyCombo(keyCode: UInt32(kVK_ANSI_A),
                          carbonModifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
    #expect(all.display == "⌃⌥⇧⌘A")
}

@Test func hotKeyComboCodable() throws {
    let c = HotKeyCombo(keyCode: 42, carbonModifiers: UInt32(cmdKey))
    let back = try JSONDecoder().decode(HotKeyCombo.self, from: JSONEncoder().encode(c))
    #expect(back == c)
}
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `swift test`
Expected: 編譯失敗 `cannot find 'Preferences' in scope`。

- [ ] **Step 3: 實作 `Sources/ScreenMacCore/Preferences.swift`**

```swift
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
```

- [ ] **Step 4: 跑測試確認通過**

Run: `swift test`
Expected: 全部 PASS(含 Task 2 的冒煙測試,共 6 tests)。

- [ ] **Step 5: Commit**

```bash
git add Sources/ScreenMacCore/Preferences.swift Tests/ScreenMacCoreTests/PreferencesTests.swift
git commit -m "feat: Preferences store + HotKeyCombo with persistence and display names

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: L10n 雙語字串表(TDD)

**Files:**
- Create: `Sources/ScreenMacCore/L10n.swift`
- Test: `Tests/ScreenMacCoreTests/L10nTests.swift`

- [ ] **Step 1: 寫失敗測試**

```swift
import Testing
@testable import ScreenMacCore

@Test func allKeysHaveBothLanguages() {
    for key in L10n.Key.allCases {
        #expect(!L10n.string(key, .zh).isEmpty, "missing zh for \(key)")
        #expect(!L10n.string(key, .en).isEmpty, "missing en for \(key)")
    }
}

@Test func formattedKey() {
    #expect(L10n.string(.hotkeyHint, .zh).contains("%@"))
    #expect(L10n.string(.zoomRendering, .en).contains("%d"))
}
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `swift test`
Expected: 編譯失敗 `cannot find 'L10n' in scope`。

- [ ] **Step 3: 實作 `Sources/ScreenMacCore/L10n.swift`**

```swift
import Foundation

/// Resolved (concrete) UI language after applying the `.system` preference.
enum ResolvedLanguage { case zh, en }

extension Preferences {
    var effectiveLanguage: ResolvedLanguage {
        switch language {
        case .zh: return .zh
        case .en: return .en
        case .system:
            return (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? .zh : .en
        }
    }
}

/// Bilingual string table. Every UI string goes through here — never hardcode.
enum L10n {
    enum Key: CaseIterable {
        case recordFullScreen, recordWindow, recordRegion
        case hotkeyHint
        case recentRecording, applyZoom, revealInFinder
        case zoomRendering, zoomFailed, retry
        case settings, quit
        case statusTooltipIdle, statusTooltipRecording
        case tabGeneral, tabRecording, tabZoom, tabShortcuts
        case languageLabel, langSystem, langZh, langEn
        case saveLocation, choose
        case showPanelAfterStop
        case frameRate, systemAudio, microphone
        case zoomScaleLabel, zoomHoldLabel, zoomSmoothingLabel, resetDefaults
        case shortcutRecord, shortcutManualZoom, shortcutFieldHint, shortcutConflict
        case settingsTitle
    }

    /// Translate using the current preference (formats args if given).
    static func t(_ key: Key, _ args: CVarArg...) -> String {
        let fmt = string(key, Preferences.shared.effectiveLanguage)
        return args.isEmpty ? fmt : String(format: fmt, arguments: args)
    }

    static func string(_ key: Key, _ lang: ResolvedLanguage) -> String {
        (lang == .zh ? zh[key] : en[key]) ?? ""
    }

    /// Relative-time formatter matching the UI language ("2 分鐘前" / "2 minutes ago").
    static func relativeFormatter() -> RelativeDateTimeFormatter {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: Preferences.shared.effectiveLanguage == .zh ? "zh_TW" : "en_US")
        return f
    }

    private static let zh: [Key: String] = [
        .recordFullScreen: "全螢幕", .recordWindow: "視窗", .recordRegion: "區域",
        .hotkeyHint: "%@ 隨時開錄 / 停止全螢幕錄影",
        .recentRecording: "最近錄影", .applyZoom: "套用 Auto-Zoom", .revealInFinder: "在 Finder 顯示",
        .zoomRendering: "Auto-Zoom 算圖中… %d%%", .zoomFailed: "算圖失敗", .retry: "重試",
        .settings: "設定…", .quit: "結束 ScreenMac",
        .statusTooltipIdle: "ScreenMac — 點一下開啟面板",
        .statusTooltipRecording: "錄影中 — 點一下停止",
        .tabGeneral: "一般", .tabRecording: "錄影", .tabZoom: "Zoom", .tabShortcuts: "快捷鍵",
        .languageLabel: "語言", .langSystem: "跟隨系統", .langZh: "中文", .langEn: "English",
        .saveLocation: "儲存位置", .choose: "選擇…",
        .showPanelAfterStop: "停止錄影後顯示面板",
        .frameRate: "影格率", .systemAudio: "系統音訊", .microphone: "麥克風",
        .zoomScaleLabel: "放大倍率", .zoomHoldLabel: "停留時間",
        .zoomSmoothingLabel: "緩動平滑", .resetDefaults: "還原預設值",
        .shortcutRecord: "開始 / 停止錄影", .shortcutManualZoom: "手動縮放(錄影中)",
        .shortcutFieldHint: "點擊欄位後按新組合鍵即可更換", .shortcutConflict: "已被占用",
        .settingsTitle: "ScreenMac 設定"
    ]

    private static let en: [Key: String] = [
        .recordFullScreen: "Screen", .recordWindow: "Window", .recordRegion: "Region",
        .hotkeyHint: "%@ to start / stop full-screen recording",
        .recentRecording: "Recent Recording", .applyZoom: "Apply Auto-Zoom", .revealInFinder: "Reveal in Finder",
        .zoomRendering: "Rendering Auto-Zoom… %d%%", .zoomFailed: "Render failed", .retry: "Retry",
        .settings: "Settings…", .quit: "Quit ScreenMac",
        .statusTooltipIdle: "ScreenMac — click to open the panel",
        .statusTooltipRecording: "Recording — click to stop",
        .tabGeneral: "General", .tabRecording: "Recording", .tabZoom: "Zoom", .tabShortcuts: "Shortcuts",
        .languageLabel: "Language", .langSystem: "System", .langZh: "中文", .langEn: "English",
        .saveLocation: "Save Location", .choose: "Choose…",
        .showPanelAfterStop: "Show panel after stopping",
        .frameRate: "Frame Rate", .systemAudio: "System Audio", .microphone: "Microphone",
        .zoomScaleLabel: "Zoom scale", .zoomHoldLabel: "Hold duration",
        .zoomSmoothingLabel: "Smoothing", .resetDefaults: "Reset Defaults",
        .shortcutRecord: "Start / Stop Recording", .shortcutManualZoom: "Manual zoom (while recording)",
        .shortcutFieldHint: "Click a field, then press the new key combo", .shortcutConflict: "In use",
        .settingsTitle: "ScreenMac Settings"
    ]
}
```

- [ ] **Step 4: 跑測試確認通過**

Run: `swift test`
Expected: 全部 PASS。

- [ ] **Step 5: Commit**

```bash
git add Sources/ScreenMacCore/L10n.swift Tests/ScreenMacCoreTests/L10nTests.swift
git commit -m "feat: bilingual string table with system-language resolution

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: Icons 程式碼繪製工廠(TDD)

**Files:**
- Create: `Sources/ScreenMacCore/Icons.swift`
- Test: `Tests/ScreenMacCoreTests/IconsTests.swift`

- [ ] **Step 1: 寫失敗測試**

```swift
import Testing
import AppKit
@testable import ScreenMacCore

private func hasVisiblePixels(_ image: NSImage) -> Bool {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff) else { return false }
    for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.1 { return true }
        }
    }
    return false
}

@Test func everyGlyphRenders() {
    for glyph in Icons.Glyph.allCases {
        let img = Icons.image(glyph, pointSize: 24, color: .black)
        #expect(img.size == NSSize(width: 24, height: 24))
        #expect(hasVisiblePixels(img), "empty glyph: \(glyph)")
    }
}

@Test func statusIconStates() {
    let idle = Icons.statusIcon(recording: false)
    let rec = Icons.statusIcon(recording: true)
    #expect(idle.isTemplate)
    #expect(!rec.isTemplate)
    #expect(hasVisiblePixels(idle) && hasVisiblePixels(rec))
}
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `swift test`
Expected: 編譯失敗 `cannot find 'Icons' in scope`。

- [ ] **Step 3: 實作 `Sources/ScreenMacCore/Icons.swift`**

實心圓潤(Solid)風格,24×24 設計座標、flipped(y 向下,同 SVG mockup)。負空間用 `.destinationOut` 挖出:

```swift
import AppKit

/// Code-drawn solid-rounded icon set — the app's visual identity. All glyphs are
/// designed on a flipped 24×24 grid; negative space is punched out with
/// .destinationOut so icons stay a single tintable silhouette.
enum Icons {
    enum Glyph: CaseIterable {
        case fullScreen, window, region, record, stop, sliders
        case tabGeneral, tabRecording, tabZoom, tabShortcuts
    }

    static func image(_ glyph: Glyph, pointSize: CGFloat = 24, color: NSColor = .labelColor) -> NSImage {
        NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: rect.width / 24, y: rect.height / 24)
            color.setFill()
            color.setStroke()
            draw(glyph)
            return true
        }
    }

    /// Menu-bar icon. Idle: template record glyph (adapts to menu bar theme).
    /// Recording: red stop glyph, not template so the red survives.
    static func statusIcon(recording: Bool) -> NSImage {
        let img = image(recording ? .stop : .record, pointSize: 18,
                        color: recording ? .systemRed : .black)
        img.isTemplate = !recording
        return img
    }

    // MARK: - Drawing (24×24 flipped grid)

    private static func draw(_ glyph: Glyph) {
        switch glyph {
        case .fullScreen:
            rounded(3, 4, 18, 13, r: 3)
            bar(8, 19, 8, 2.4)

        case .window:
            rounded(3, 4, 18, 16, r: 3)
            punch(NSBezierPath(rect: NSRect(x: 3, y: 8.4, width: 18, height: 1.6)))

        case .region:
            // Four corner brackets + centre square.
            bar(4, 4, 2.6, 6);    bar(4, 4, 6, 2.6)        // top-left
            bar(17.4, 4, 2.6, 6); bar(14, 4, 6, 2.6)       // top-right
            bar(4, 14, 2.6, 6);   bar(4, 17.4, 6, 2.6)     // bottom-left
            bar(17.4, 14, 2.6, 6); bar(14, 17.4, 6, 2.6)   // bottom-right
            rounded(9.5, 9.5, 5, 5, r: 1.2)

        case .record:
            // Donut ring + solid centre dot.
            oval(4, 4, 16, 16)
            punch(NSBezierPath(ovalIn: NSRect(x: 7.4, y: 7.4, width: 9.2, height: 9.2)))
            oval(8.6, 8.6, 6.8, 6.8)

        case .stop:
            rounded(5, 5, 14, 14, r: 3.5)

        case .sliders:
            for (y, knobX): (CGFloat, CGFloat) in [(6.2, 9.5), (10.7, 15.0), (15.2, 8.0)] {
                bar(4, y, 16, 2.6)
                let cy = y + 1.3
                punch(NSBezierPath(ovalIn: NSRect(x: knobX - 2.6, y: cy - 2.6, width: 5.2, height: 5.2)))
                oval(knobX - 1.6, cy - 1.6, 3.2, 3.2)
            }

        case .tabGeneral:
            rounded(4, 4, 16, 16, r: 5)
            punch(NSBezierPath(ovalIn: NSRect(x: 8, y: 8, width: 8, height: 8)))
            oval(10, 10, 4, 4)

        case .tabRecording:
            draw(.record)

        case .tabZoom:
            // Magnifier ring with a "+" inside and a 45° handle.
            oval(4, 4, 13, 13)
            punch(NSBezierPath(ovalIn: NSRect(x: 6.6, y: 6.6, width: 7.8, height: 7.8)))
            bar(8.3, 9.7, 4.4, 1.6)
            bar(9.7, 8.3, 1.6, 4.4)
            let handle = NSBezierPath()
            handle.move(to: NSPoint(x: 15.4, y: 15.4))
            handle.line(to: NSPoint(x: 19.4, y: 19.4))
            handle.lineWidth = 2.6
            handle.lineCapStyle = .round
            handle.stroke()

        case .tabShortcuts:
            rounded(4, 4, 16, 16, r: 3.5)
            punch(NSBezierPath(rect: NSRect(x: 8, y: 9.2, width: 8, height: 1.8)))
            punch(NSBezierPath(rect: NSRect(x: 8, y: 13, width: 8, height: 1.8)))
        }
    }

    // MARK: - Primitives

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat) {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                     xRadius: r, yRadius: r).fill()
    }

    /// Capsule bar (radius = half the short side).
    private static func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        rounded(x, y, w, h, r: min(w, h) / 2)
    }

    private static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        NSBezierPath(ovalIn: NSRect(x: x, y: y, width: w, height: h)).fill()
    }

    /// Erase `path` from what's been drawn so far (negative space).
    private static func punch(_ path: NSBezierPath) {
        guard let ctx = NSGraphicsContext.current else { return }
        let saved = ctx.compositingOperation
        ctx.compositingOperation = .destinationOut
        path.fill()
        ctx.compositingOperation = saved
    }
}
```

- [ ] **Step 4: 跑測試確認通過**

Run: `swift test`
Expected: 全部 PASS。

- [ ] **Step 5: Commit**

```bash
git add Sources/ScreenMacCore/Icons.swift Tests/ScreenMacCoreTests/IconsTests.swift
git commit -m "feat: code-drawn solid-rounded icon set + status bar icon states

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: RecordingEngine 讀 Preferences + recordingStartDate

**Files:**
- Modify: `Sources/ScreenMacCore/RecordingEngine.swift`

- [ ] **Step 1: 加 recordingStartDate 屬性**

在 `private(set) var outputURL: URL?`(約 line 58)後加:

```swift
    /// Wall-clock time recording started — drives the status-bar elapsed timer.
    private(set) var recordingStartDate: Date?
```

- [ ] **Step 2: start() 讀取 Preferences**

`config.minimumFrameInterval = CMTime(value: 1, timescale: 60)`(約 line 91)起的設定區塊改為:

```swift
        let prefs = Preferences.shared
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(prefs.fps))
        config.queueDepth = 6

        // System audio (macOS 13+)
        config.capturesAudio = prefs.captureSystemAudio
        config.sampleRate = 48_000
        config.channelCount = 2

        // Microphone (macOS 15+) — no BlackHole needed.
        config.captureMicrophone = prefs.captureMicrophone
```

- [ ] **Step 3: 手動縮放快捷鍵改讀 Preferences**

原 `zoomHotKey = HotKey(keyCode: UInt32(kVK_ANSI_Z), ...)`(約 line 120)改為:

```swift
        // Manual-zoom hotkey during recording (default ⌃⌥Z, user-configurable).
        let zoomCombo = prefs.manualZoomHotKey
        zoomHotKey = HotKey(keyCode: zoomCombo.keyCode,
                            modifiers: zoomCombo.carbonModifiers) { [weak self] in
            self?.clickLogger.toggleManualZoom()
        }
        debugLog("zoom hotkey (\(zoomCombo.display)) registered: \(zoomHotKey != nil)")
```

- [ ] **Step 4: 記錄/清除開始時間**

`isRecording = true`(約 line 126)改為:

```swift
        isRecording = true
        recordingStartDate = Date()
```

`stop()` 裡 `isRecording = false`(約 line 177)後加:

```swift
        recordingStartDate = nil
```

- [ ] **Step 5: 輸出資料夾改讀 Preferences**

`makeOutputURL()`(約 line 330)改為:

```swift
    static func makeOutputURL() -> URL {
        let folder = Preferences.shared.resolvedSaveDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Self.timestamp()
        return folder.appendingPathComponent("Recording-\(stamp).mov")
    }
```

- [ ] **Step 6: 建置 + 測試**

Run: `swift build && swift test`
Expected: 通過,無錯誤。

- [ ] **Step 7: Commit**

```bash
git add Sources/ScreenMacCore/RecordingEngine.swift
git commit -m "feat: engine reads Preferences (fps, audio, save dir, zoom hotkey) + start date

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 7: ZoomRenderer 讀 Preferences + onProgress

**Files:**
- Modify: `Sources/ScreenMacCore/ZoomRenderer.swift`

- [ ] **Step 1: 旋鈕改為 Tuning 結構**

刪除 static let `zoomScale` / `holdWindow` / `smoothing`(line 28-31,保留 `sampleRate` 與 `flipY`),加入:

```swift
    /// Tuning knobs, loaded from Preferences per render (UI-adjustable).
    struct Tuning {
        var scale: CGFloat
        var hold: Double
        var smoothing: CGFloat

        static func fromPreferences() -> Tuning {
            let p = Preferences.shared
            return Tuning(scale: CGFloat(p.zoomScale),
                          hold: p.zoomHold,
                          smoothing: CGFloat(p.zoomSmoothing))
        }
    }
```

- [ ] **Step 2: render 簽名加 tuning 與 onProgress**

```swift
    static func render(recording url: URL,
                       tuning: Tuning = .fromPreferences(),
                       onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
```

`buildSamples` 呼叫處改為:

```swift
        let samples = buildSamples(clicks: clicks, duration: totalSeconds, size: size,
                                   tuning: tuning)
```

- [ ] **Step 3: 匯出加進度監聽**

`try await export.export(to: outURL, as: .mov)`(約 line 78)改為:

```swift
        let progressTask = Task {
            for await state in export.states(updateInterval: 0.5) {
                if case .exporting(let progress) = state {
                    onProgress?(progress.fractionCompleted)
                }
            }
        }
        defer { progressTask.cancel() }
        try await export.export(to: outURL, as: .mov)
```

- [ ] **Step 4: buildSamples / target 傳遞 tuning**

```swift
    private static func buildSamples(clicks: [ClickLogger.Keyframe],
                                     duration: Double,
                                     size: CGSize,
                                     tuning: Tuning) -> [Sample] {
        let dt = 1.0 / sampleRate
        var samples: [Sample] = []

        var curScale: CGFloat = 1.0
        var curFocus = CGPoint(x: 0.5, y: 0.5)

        var t = 0.0
        while t <= duration {
            let (targetScale, targetFocus) = target(at: t, clicks: clicks, tuning: tuning)
            curScale += (targetScale - curScale) * tuning.smoothing
            curFocus.x += (targetFocus.x - curFocus.x) * tuning.smoothing
            curFocus.y += (targetFocus.y - curFocus.y) * tuning.smoothing
            samples.append(Sample(time: t, transform: transform(scale: curScale,
                                                                 focus: curFocus,
                                                                 size: size)))
            t += dt
        }
        // Guarantee a terminal sample so the last ramp covers the full duration.
        if let last = samples.last, last.time < duration {
            samples.append(Sample(time: duration, transform: last.transform))
        }
        return samples
    }

    private static func target(at t: Double,
                               clicks: [ClickLogger.Keyframe],
                               tuning: Tuning) -> (CGFloat, CGPoint) {
        // Manual hotkey zoom (sustained) wins: hold the zoom from a "zin" until
        // the matching "zout", regardless of the click hold window.
        var manual: ClickLogger.Keyframe?
        for k in clicks where (k.kind == "zin" || k.kind == "zout") && k.time <= t {
            manual = k
        }
        if let m = manual, m.kind == "zin" {
            return (tuning.scale, CGPoint(x: m.x, y: m.y))
        }

        // Otherwise, transient auto-zoom: most recent click still inside its window.
        var active: ClickLogger.Keyframe?
        for c in clicks where (c.kind == nil || c.kind == "click")
            && c.time <= t && t <= c.time + tuning.hold {
            active = c
        }
        if let c = active {
            return (tuning.scale, CGPoint(x: c.x, y: c.y))
        }
        return (1.0, CGPoint(x: 0.5, y: 0.5))
    }
```

(`transform(scale:focus:size:)` 不變。)

- [ ] **Step 5: 建置 + 測試**

Run: `swift build && swift test`
Expected: 通過。

- [ ] **Step 6: Commit**

```bash
git add Sources/ScreenMacCore/ZoomRenderer.swift
git commit -m "feat: ZoomRenderer reads Preferences knobs, reports export progress

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 8: PanelView + PanelModel + PanelController

**Files:**
- Create: `Sources/ScreenMacCore/PanelView.swift`
- Create: `Sources/ScreenMacCore/PanelController.swift`

- [ ] **Step 1: 建立 `Sources/ScreenMacCore/PanelView.swift`**

```swift
import SwiftUI
import AVFoundation
import AppKit

/// Closures the panel invokes — provided by MenuBarController so the view stays
/// decoupled from the recording machinery.
struct PanelActions {
    var recordFullScreen: () -> Void
    var recordWindow: () -> Void
    var recordRegion: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

/// Observable state for the panel's "recent recording" section.
@MainActor
final class PanelModel: ObservableObject {
    struct Recent {
        let url: URL
        let modified: Date
        let duration: Double
        let thumbnail: NSImage?
    }
    enum ZoomState: Equatable {
        case idle
        case rendering(Double)   // fraction 0...1
        case failed(String)
    }

    @Published var recent: Recent?
    @Published var zoomState: ZoomState = .idle

    /// Reload metadata + thumbnail for the given recording (nil hides the section).
    func refresh(url: URL?) {
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            recent = nil
            return
        }
        Task {
            let asset = AVURLAsset(url: url)
            let duration = (try? await asset.load(.duration).seconds) ?? 0
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 135)
            let time = CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)
            let cg = try? await gen.image(at: time).image
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = attrs?[.modificationDate] as? Date ?? Date()
            self.recent = Recent(url: url, modified: modified, duration: duration,
                                 thumbnail: cg.map { NSImage(cgImage: $0, size: .zero) })
        }
    }

    func applyZoom() {
        guard let recent else { return }
        if case .rendering = zoomState { return }   // already rendering
        zoomState = .rendering(0)
        Task {
            do {
                let out = try await ZoomRenderer.render(recording: recent.url) { fraction in
                    Task { @MainActor in self.zoomState = .rendering(fraction) }
                }
                self.zoomState = .idle
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } catch {
                self.zoomState = .failed(error.localizedDescription)
            }
        }
    }

    func revealInFinder() {
        guard let recent else { return }
        NSWorkspace.shared.activateFileViewerSelecting([recent.url])
    }

    func openRecording() {
        guard let recent else { return }
        NSWorkspace.shared.open(recent.url)
    }
}

/// The CleanShot-style main panel content.
struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var prefs = Preferences.shared
    let actions: PanelActions

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SourceButton(glyph: .fullScreen, title: L10n.t(.recordFullScreen),
                             action: actions.recordFullScreen)
                SourceButton(glyph: .window, title: L10n.t(.recordWindow),
                             action: actions.recordWindow)
                SourceButton(glyph: .region, title: L10n.t(.recordRegion),
                             action: actions.recordRegion)
            }
            .padding(EdgeInsets(top: 12, leading: 12, bottom: 4, trailing: 12))

            Text(L10n.t(.hotkeyHint, prefs.recordHotKey.display))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)

            if model.recent != nil {
                Divider().padding(.horizontal, 12)
                recentSection
            }

            Divider().padding(.horizontal, 12)
            footer
        }
        .frame(width: 296)
    }

    // MARK: - Recent recording

    @ViewBuilder private var recentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t(.recentRecording))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            if let recent = model.recent {
                HStack(alignment: .top, spacing: 10) {
                    thumbnailView(recent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recent.url.lastPathComponent)
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(L10n.relativeFormatter().localizedString(for: recent.modified, relativeTo: Date())) · \(Self.mmss(recent.duration))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        zoomRow
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 10, trailing: 14))
    }

    private func thumbnailView(_ recent: PanelModel.Recent) -> some View {
        Group {
            if let thumb = recent.thumbnail {
                Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator, lineWidth: 1))
        .onTapGesture { model.openRecording() }
    }

    @ViewBuilder private var zoomRow: some View {
        switch model.zoomState {
        case .idle:
            HStack(spacing: 6) {
                chip(L10n.t(.applyZoom), prominent: true) { model.applyZoom() }
                chip(L10n.t(.revealInFinder), prominent: false) { model.revealInFinder() }
            }
        case .rendering(let fraction):
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t(.zoomRendering, Int(fraction * 100)))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tint)
                ProgressView(value: fraction)
                    .controlSize(.small)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 3) {
                Text("\(L10n.t(.zoomFailed)): \(message)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .lineLimit(2)
                chip(L10n.t(.retry), prominent: true) { model.applyZoom() }
            }
        }
    }

    private func chip(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(prominent ? AnyShapeStyle(.tint.opacity(0.25))
                                      : AnyShapeStyle(.quaternary),
                            in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Button(action: actions.openSettings) {
                HStack(spacing: 6) {
                    Image(nsImage: Icons.image(.sliders, pointSize: 14, color: .secondaryLabelColor))
                    Text(L10n.t(.settings)).font(.system(size: 12))
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button(action: actions.quit) {
                Text(L10n.t(.quit)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(EdgeInsets(top: 9, leading: 14, bottom: 11, trailing: 14))
    }

    static func mmss(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Big source button with hover highlight.
private struct SourceButton: View {
    let glyph: Icons.Glyph
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(nsImage: Icons.image(glyph, pointSize: 26, color: .labelColor))
                Text(title).font(.system(size: 11))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.quinary)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
```

- [ ] **Step 2: 建立 `Sources/ScreenMacCore/PanelController.swift`**

```swift
import AppKit
import SwiftUI

/// Borderless floating card anchored under the status item — the CleanShot-style
/// main panel. Closes on outside click or Esc. Rebuilt on every show so SwiftUI
/// sizing and state stay fresh.
@MainActor
final class PanelController {
    private var panel: NSPanel?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    let model = PanelModel()
    private let actions: PanelActions

    init(actions: PanelActions) {
        self.actions = actions
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle(relativeTo button: NSStatusBarButton?) {
        if isVisible { close() } else { show(relativeTo: button) }
    }

    func show(relativeTo button: NSStatusBarButton?) {
        close()

        let host = NSHostingView(rootView: PanelView(model: model, actions: actions))
        host.frame.size = host.fittingSize

        let panel = KeyablePanel(contentRect: NSRect(origin: .zero, size: host.frame.size),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: host.frame.size))
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)
        panel.contentView = effect

        panel.setFrameOrigin(origin(for: host.frame.size, under: button))
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        // Any click outside the panel closes it.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        // Esc closes it.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.close()
                return nil
            }
            return event
        }
    }

    func close() {
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
    }

    /// Centred under the status-item button, clamped to the screen edge.
    private func origin(for size: NSSize, under button: NSStatusBarButton?) -> NSPoint {
        guard let button, let btnWindow = button.window,
              let screen = btnWindow.screen ?? NSScreen.main else {
            return .zero
        }
        let btnFrame = btnWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var x = btnFrame.midX - size.width / 2
        let y = btnFrame.minY - size.height - 6
        let visible = screen.visibleFrame
        x = max(visible.minX + 8, min(x, visible.maxX - size.width - 8))
        return NSPoint(x: x, y: y)
    }
}

/// Borderless panels can't become key by default — but we need key status for
/// Esc handling and button clicks.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
```

- [ ] **Step 3: 建置 + 測試**

Run: `swift build && swift test`
Expected: 通過(此 task 無新單元測試;UI 在 Task 12 手動驗收)。

- [ ] **Step 4: Commit**

```bash
git add Sources/ScreenMacCore/PanelView.swift Sources/ScreenMacCore/PanelController.swift
git commit -m "feat: CleanShot-style main panel (SwiftUI in borderless NSPanel)

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 9: SettingsView + SettingsWindowController

**Files:**
- Create: `Sources/ScreenMacCore/SettingsView.swift`

- [ ] **Step 1: 建立 `Sources/ScreenMacCore/SettingsView.swift`**

```swift
import SwiftUI
import AppKit

/// Singleton window host for the settings UI.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView())
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.title = L10n.t(.settingsTitle)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var prefs = Preferences.shared

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label { Text(L10n.t(.tabGeneral)) } icon: {
                    Image(nsImage: Icons.image(.tabGeneral, pointSize: 18)) } }
            recordingTab
                .tabItem { Label { Text(L10n.t(.tabRecording)) } icon: {
                    Image(nsImage: Icons.image(.tabRecording, pointSize: 18)) } }
            zoomTab
                .tabItem { Label { Text(L10n.t(.tabZoom)) } icon: {
                    Image(nsImage: Icons.image(.tabZoom, pointSize: 18)) } }
            shortcutsTab
                .tabItem { Label { Text(L10n.t(.tabShortcuts)) } icon: {
                    Image(nsImage: Icons.image(.tabShortcuts, pointSize: 18)) } }
        }
        .frame(width: 440)
        .padding(.bottom, 4)
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            Picker(L10n.t(.languageLabel), selection: $prefs.language) {
                Text(L10n.t(.langSystem)).tag(AppLanguage.system)
                Text(L10n.t(.langZh)).tag(AppLanguage.zh)
                Text(L10n.t(.langEn)).tag(AppLanguage.en)
            }
            .pickerStyle(.segmented)

            LabeledContent(L10n.t(.saveLocation)) {
                HStack(spacing: 8) {
                    Text(prefs.resolvedSaveDirectory.path)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Button(L10n.t(.choose)) { chooseFolder() }
                }
            }

            Toggle(L10n.t(.showPanelAfterStop), isOn: $prefs.showPanelAfterStop)
        }
        .padding(20)
    }

    private var recordingTab: some View {
        Form {
            Picker(L10n.t(.frameRate), selection: $prefs.fps) {
                Text("30 fps").tag(30)
                Text("60 fps").tag(60)
            }
            .pickerStyle(.segmented)
            Toggle(L10n.t(.systemAudio), isOn: $prefs.captureSystemAudio)
            Toggle(L10n.t(.microphone), isOn: $prefs.captureMicrophone)
        }
        .padding(20)
    }

    private var zoomTab: some View {
        Form {
            sliderRow(L10n.t(.zoomScaleLabel), $prefs.zoomScale, 1.2...2.5,
                      display: String(format: "%.1f×", prefs.zoomScale))
            sliderRow(L10n.t(.zoomHoldLabel), $prefs.zoomHold, 0.5...4.0,
                      display: String(format: "%.1fs", prefs.zoomHold))
            sliderRow(L10n.t(.zoomSmoothingLabel), $prefs.zoomSmoothing, 0.05...0.4,
                      display: String(format: "%.2f", prefs.zoomSmoothing))
            HStack {
                Spacer()
                Button(L10n.t(.resetDefaults)) { prefs.resetZoomDefaults() }
            }
        }
        .padding(20)
    }

    private var shortcutsTab: some View {
        Form {
            LabeledContent(L10n.t(.shortcutRecord)) {
                ShortcutRecorderField(combo: $prefs.recordHotKey)
            }
            LabeledContent(L10n.t(.shortcutManualZoom)) {
                ShortcutRecorderField(combo: $prefs.manualZoomHotKey)
            }
            Text(L10n.t(.shortcutFieldHint))
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(20)
    }

    // MARK: - Helpers

    private func sliderRow(_ label: String, _ value: Binding<Double>,
                           _ range: ClosedRange<Double>, display: String) -> some View {
        HStack {
            Text(label).frame(width: 90, alignment: .leading)
            Slider(value: value, in: range)
            Text(display).monospacedDigit()
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }

    private func chooseFolder() {
        let dlg = NSOpenPanel()
        dlg.canChooseFiles = false
        dlg.canChooseDirectories = true
        dlg.canCreateDirectories = true
        dlg.directoryURL = prefs.resolvedSaveDirectory
        if dlg.runModal() == .OK, let url = dlg.url {
            prefs.saveDirectoryPath = url.path
        }
    }
}

/// Click-to-record hotkey field. Captures the next modifier+key press, validates
/// it by test-registering a Carbon hotkey, then writes it to the binding.
/// Conflict → red border + revert.
struct ShortcutRecorderField: NSViewRepresentable {
    @Binding var combo: HotKeyCombo

    func makeNSView(context: Context) -> RecorderView { RecorderView(combo: $combo) }
    func updateNSView(_ view: RecorderView, context: Context) { view.refresh(combo) }

    final class RecorderView: NSView {
        private let binding: Binding<HotKeyCombo>
        private var recording = false
        private var conflict = false
        private let label = NSTextField(labelWithString: "")

        init(combo: Binding<HotKeyCombo>) {
            binding = combo
            super.init(frame: NSRect(x: 0, y: 0, width: 130, height: 24))
            wantsLayer = true
            layer?.cornerRadius = 6
            layer?.borderWidth = 1
            label.font = .systemFont(ofSize: 12)
            label.alignment = .center
            addSubview(label)
            refresh(combo.wrappedValue)
        }
        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: 130, height: 24) }

        override func mouseDown(with event: NSEvent) {
            recording = true
            conflict = false
            window?.makeFirstResponder(self)
            label.stringValue = "…"
            restyle()
        }

        override func resignFirstResponder() -> Bool {
            recording = false
            refresh(binding.wrappedValue)
            return super.resignFirstResponder()
        }

        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == 53 {   // Esc cancels
                recording = false
                refresh(binding.wrappedValue)
                return
            }
            let mods = HotKeyCombo.carbonFlags(from: event.modifierFlags)
            guard mods != 0 else { NSSound.beep(); return }   // require a modifier
            let candidate = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)

            // Re-picking the current combo is always fine (it's "taken" by us).
            if candidate == binding.wrappedValue {
                recording = false
                refresh(candidate)
                return
            }
            // Validate: can the system actually register it? (probe unregisters
            // on deinit immediately)
            if HotKey(keyCode: candidate.keyCode, modifiers: candidate.carbonModifiers,
                      action: {}) != nil {
                conflict = false
                recording = false
                binding.wrappedValue = candidate
                refresh(candidate)
            } else {
                conflict = true
                label.stringValue = L10n.t(.shortcutConflict)
                restyle()
            }
        }

        func refresh(_ combo: HotKeyCombo) {
            if !recording { label.stringValue = combo.display }
            restyle()
        }

        override func layout() {
            super.layout()
            label.frame = bounds.insetBy(dx: 4, dy: 3)
        }

        private func restyle() {
            layer?.borderColor = (conflict ? NSColor.systemRed : NSColor.separatorColor).cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        }
    }
}
```

- [ ] **Step 2: 建置 + 測試**

Run: `swift build && swift test`
Expected: 通過。

- [ ] **Step 3: Commit**

```bash
git add Sources/ScreenMacCore/SettingsView.swift
git commit -m "feat: settings window (general/recording/zoom/shortcuts) with hotkey recorder

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 10: MenuBarController 改寫(兩態圖示 + 計時 + 面板)

**Files:**
- Modify: `Sources/ScreenMacCore/MenuBarController.swift`(完整取代)

- [ ] **Step 1: 完整取代檔案內容**

```swift
import AppKit

/// Status-bar face of the app. Idle: any click toggles the main panel.
/// Recording: red icon + elapsed timer, any click stops immediately.
@MainActor
final class MenuBarController {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let engine = RecordingEngine()
    private let regionSelector = RegionSelector()
    private let windowPicker = WindowPicker()
    private var panel: PanelController!
    private var timer: Timer?
    private var busy = false

    init() {
        panel = PanelController(actions: PanelActions(
            recordFullScreen: { [weak self] in self?.beginRecording(.fullScreen) },
            recordWindow: { [weak self] in self?.pickWindowAndRecord() },
            recordRegion: { [weak self] in self?.pickRegionAndRecord() },
            openSettings: { [weak self] in
                self?.panel.close()
                SettingsWindowController.shared.show()
            },
            quit: { NSApp.terminate(nil) }))

        configureButton(recording: false)
        engine.onStateChange = { [weak self] recording in
            self?.recordingStateChanged(recording)
        }
    }

    // MARK: - Status item

    private func configureButton(recording: Bool) {
        guard let button = statusItem.button else { return }
        button.image = Icons.statusIcon(recording: recording)
        button.imagePosition = recording ? .imageLeft : .imageOnly
        if !recording { button.attributedTitle = NSAttributedString(string: "") }
        button.toolTip = L10n.t(recording ? .statusTooltipRecording : .statusTooltipIdle)
        button.target = self
        button.action = #selector(statusButtonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func statusButtonClicked() {
        if engine.isRecording {
            stopRecording()
        } else {
            panel.model.refresh(url: engine.outputURL)
            panel.toggle(relativeTo: statusItem.button)
        }
    }

    // MARK: - Recording state

    private func recordingStateChanged(_ recording: Bool) {
        configureButton(recording: recording)
        if recording {
            startTimer()
        } else {
            stopTimer()
            if Preferences.shared.showPanelAfterStop {
                panel.model.refresh(url: engine.outputURL)
                panel.show(relativeTo: statusItem.button)
            }
        }
    }

    private func startTimer() {
        updateElapsed()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateElapsed() }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateElapsed() {
        guard let start = engine.recordingStartDate, let button = statusItem.button else { return }
        let s = Int(Date().timeIntervalSince(start))
        button.attributedTitle = NSAttributedString(
            string: String(format: " %d:%02d", s / 60, s % 60),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.systemRed,
                .baselineOffset: 1
            ])
    }

    // MARK: - Actions

    /// Global-hotkey entry: start full-screen or stop, whichever applies.
    func toggleRecording() {
        if engine.isRecording {
            stopRecording()
        } else {
            beginRecording(.fullScreen)
        }
    }

    private func beginRecording(_ target: CaptureTarget) {
        guard !busy, !engine.isRecording else { return }
        panel.close()
        busy = true
        Task {
            do { try await engine.start(target: target) }
            catch { self.presentError(error) }
            self.busy = false
        }
    }

    private func stopRecording() {
        guard !busy, engine.isRecording else { return }
        busy = true
        Task {
            await engine.stop()
            self.busy = false
        }
    }

    private func pickWindowAndRecord() {
        panel.close()
        windowPicker.pick { [weak self] filter in
            guard let self, let filter else { return }
            self.beginRecording(.window(filter))
        }
    }

    private func pickRegionAndRecord() {
        panel.close()
        regionSelector.begin { [weak self] rect in
            guard let self, let rect else { return }
            self.beginRecording(.region(rect))
        }
    }

    // MARK: - Hooks (debug + lifecycle)

    /// Debug hook: lets the app auto-attempt a recording on launch so the
    /// permission path can be diagnosed without a manual click.
    func triggerStartForDebug() { toggleRecording() }

    /// Debug hook: start a region recording with a fixed rect (AppKit points).
    func debugStartRegion(_ rect: CGRect) { beginRecording(.region(rect)) }

    var isRecording: Bool { engine.isRecording }

    /// Finalizes an in-progress recording (moov atom + zoom sidecar) before the
    /// app exits, so quitting never leaves a corrupt file.
    func stopIfRecording(_ completion: @escaping () -> Void) {
        guard engine.isRecording else { completion(); return }
        Task {
            await engine.stop()
            await MainActor.run { completion() }
        }
    }

    private func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "ScreenMac"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
```

- [ ] **Step 2: 建置 + 測試**

Run: `swift build && swift test`
Expected: 通過。舊的 `makeMenu` / `showMenu` / `applyZoom` / `openFolder` 已隨改寫移除。

- [ ] **Step 3: Commit**

```bash
git add Sources/ScreenMacCore/MenuBarController.swift
git commit -m "feat: status item rework — two-state icon, recording timer, panel toggle

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 11: 全域錄影快捷鍵(AppMain 接線)

**Files:**
- Modify: `Sources/ScreenMacCore/AppMain.swift`

- [ ] **Step 1: AppDelegate 註冊快捷鍵**

`import AppKit` 區塊加 `import Combine`。`AppDelegate` 加屬性與方法,並在 `applicationDidFinishLaunching` 裡呼叫:

```swift
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController?
    private var recordHotKey: HotKey?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menuBar = MenuBarController()
        self.menuBar = menuBar

        registerRecordHotKey()
        // Re-register whenever the user changes the combo in Settings.
        Preferences.shared.$recordHotKey
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.registerRecordHotKey() }
            }
            .store(in: &cancellables)

        // ... SCREENMAC_AUTOSTART 區塊維持不變 ...
    }

    /// (Re)register the global start/stop hotkey from Preferences.
    private func registerRecordHotKey() {
        recordHotKey = nil   // unregister the old one first
        let combo = Preferences.shared.recordHotKey
        recordHotKey = HotKey(keyCode: combo.keyCode,
                              modifiers: combo.carbonModifiers) { [weak self] in
            Task { @MainActor in self?.menuBar?.toggleRecording() }
        }
        NSLog("[ScreenMac] record hotkey (\(combo.display)) registered: \(recordHotKey != nil)")
    }

    // ... 其餘 AppDelegate 內容不變 ...
}
```

註:`DispatchQueue.main.async` 是因為 `@Published` 在 willSet 發送 — 延後一輪讓 `recordHotKey` 讀到新值。

- [ ] **Step 2: 建置 + 測試**

Run: `swift build && swift test`
Expected: 通過。

- [ ] **Step 3: Commit**

```bash
git add Sources/ScreenMacCore/AppMain.swift
git commit -m "feat: global start/stop hotkey, re-registers on preference change

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 12: 端對端驗收 + README 更新

**Files:**
- Modify: `README.md`

- [ ] **Step 1: 建 bundle 並跑自動錄影 e2e**

```bash
./Scripts/bundle.sh
SCREENMAC_AUTOSTART=1 open -n build/ScreenMac.app
sleep 14
ls -lat ~/Movies/ScreenMac/*.mov | head -3
```

Expected: 最新的 `Recording-*.mov` 存在且 > 100KB(8 秒 60fps HEVC)。若 Screen Recording 權限跳窗,授權後重跑一次。

- [ ] **Step 2: CLI 回歸驗證**

```bash
# --check-permission 照舊可用
open -n build/ScreenMac.app --args --check-permission --out /tmp/perm.txt && sleep 2 && cat /tmp/perm.txt
# --zoom 對剛剛的無點擊錄影應報 no keyframes(證明 CLI 路徑活著)
build/ScreenMac.app/Contents/MacOS/ScreenMac --zoom "$(ls -t ~/Movies/ScreenMac/Recording-*.mov | head -1)"
```

Expected: 第一行輸出 `ScreenRecordingGranted=true`;第二行輸出 `ERROR No click keyframes were found for this recording — nothing to zoom.`(exit 1)。

- [ ] **Step 3: 手動 GUI 驗收清單(啟動 `open build/ScreenMac.app` 後逐項確認)**

- 點選單列圖示 → 面板出現在圖示正下方,毛玻璃、圓角、無箭頭
- 三顆來源按鈕 hover 提亮;icon 是實心圓潤自訂樣式(非 SF Symbols)
- 點面板外部 / 按 Esc → 面板關閉
- 按 ⌥⌘R → 直接開錄;選單列變紅色 icon + 計時
- 錄影中點圖示 → 立即停止;面板自動彈出並顯示最近錄影縮圖
- 「套用 Auto-Zoom」→ 面板內出現進度條;完成後 Finder 選中 `*-zoomed.mov`
- 設定 → 四個分頁都開得起來;語言切到 English → 面板文字即時變英文
- 快捷鍵分頁點欄位 → 按新組合鍵 → 提示文字更新;新鍵立即生效
- 改儲存位置 → 下一次錄影落在新資料夾

- [ ] **Step 4: 更新 README 的使用說明**

README「Build & run」一節,把選單操作說明(原 34-39 行)換成:

```markdown
Look for the **⏺ record icon** in the menu bar.

- **Click** the icon → the main panel: pick Full Screen / Window / Region,
  apply Auto-Zoom to the last recording, open Settings, or quit
- **⌥⌘R** (configurable) → start / stop a full-screen recording from anywhere
- While recording the icon turns red with an elapsed timer — click it to stop

Settings (panel ▸ 設定…) cover frame rate, audio tracks, Auto-Zoom tuning,
shortcuts, save location, and UI language (中文 / English / system).
```

「Typical flow」與「Zoom tuning」小節的「Apply Auto-Zoom to Last Recording (right-click menu)」描述同步改為 panel 用語;`ZoomRenderer.swift` 旋鈕位置的描述改為「Settings ▸ Zoom」。

- [ ] **Step 5: 最終 commit**

```bash
git add README.md
git commit -m "docs: README reflects the new panel UI, hotkeys, and settings

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

## Self-Review 紀錄

- **Spec coverage:** 面板(Task 8/10)、狀態列兩態+計時(Task 10)、全域快捷鍵(Task 11)、設定四分頁(Task 9)、icon 集(Task 5)、雙語(Task 4)、engine/zoom 參數化+進度(Task 6/7)、錯誤處理(NSAlert 保留 Task 10;快捷鍵衝突 Task 9;zoom 失敗重試 Task 8)、測試(Task 3/4/5 單元 + Task 12 e2e/CLI)——spec 各節皆有對應 task。
- **Type consistency:** `HotKeyCombo.carbonFlags`(Task 3)↔ RecorderView(Task 9);`PanelActions`(Task 8)↔ MenuBarController init(Task 10);`Icons.Glyph` 名稱(Task 5)↔ PanelView/SettingsView 引用;`ZoomRenderer.render(recording:tuning:onProgress:)`(Task 7)↔ PanelModel.applyZoom 與 AppMain CLI(既有呼叫因參數有預設值不需改)。
- **已知取捨:** 關閉系統音訊/麥克風時 writer 仍建立對應 track(空軌),簡化優先;面板每次 show 重建(避免 SwiftUI 尺寸殘留)。
