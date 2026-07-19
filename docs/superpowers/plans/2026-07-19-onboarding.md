# 首次啟動 Onboarding Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 首次啟動顯示六頁功能導覽視窗(含互動式權限頁與一鍵重啟),可從 設定 ▸ 關於 重看。

**Architecture:** 新檔 `Onboarding.swift` 承載 window controller(mirror `SettingsWindowController` singleton 模式)、SwiftUI 分頁視圖、`OnboardingPage` 頁面定義與 relaunch 指令 builder。`Preferences.hasSeenOnboarding` 控制首次顯示;字串全走 `L10n`;插圖沿用 `Assets/cat-*-large.png`(複製進 SPM resource bundle,經 `Icons` 的 bundle loader 讀取)。

**Tech Stack:** Swift 6(v5 語言模式)、SwiftUI + AppKit、swift-testing、CoreGraphics(`CGPreflightScreenCaptureAccess`)、AVFoundation(麥克風授權狀態)。

**Spec:** `docs/superpowers/specs/2026-07-19-onboarding-design.md`

**專案鐵則:commit message 一律不加 Co-Authored-By trailer。**

---

## File Structure

| 檔案 | 動作 | 職責 |
|------|------|------|
| `Sources/PurrcastCore/Onboarding.swift` | Create | window controller、`OnboardingView`、`OnboardingPage`、`PermissionStatus`、`Relaunch` |
| `Sources/PurrcastCore/Preferences.swift` | Modify | `hasSeenOnboarding` 標記 |
| `Sources/PurrcastCore/L10n.swift` | Modify | onboarding 字串 keys(zh/en) |
| `Sources/PurrcastCore/Icons.swift` | Modify | `illustration(named:height:)` 公開插圖載入 helper |
| `Sources/PurrcastCore/AppMain.swift` | Modify | 首次啟動觸發 + `PURRCAST_OPEN_ONBOARDING` hook |
| `Sources/PurrcastCore/SettingsView.swift` | Modify | 關於 tab「功能導覽」按鈕 |
| `Package.swift` | Modify | 兩張大貓 PNG 的 `.copy` 資源 |
| `Scripts/make-icons.py` | Modify | `make_large` 同步輸出到 Resources |
| `Tests/PurrcastCoreTests/OnboardingTests.swift` | Create | 頁面定義 + relaunch builder 測試 |
| `Tests/PurrcastCoreTests/PreferencesTests.swift` | Modify | 標記預設/round-trip |
| `Tests/PurrcastCoreTests/IconsTests.swift` | Modify | illustration 載入測試 |

---

### Task 1: Preferences.hasSeenOnboarding

**Files:**
- Modify: `Sources/PurrcastCore/Preferences.swift`
- Test: `Tests/PurrcastCoreTests/PreferencesTests.swift`

- [ ] **Step 1: Write the failing test**

在 `Tests/PurrcastCoreTests/PreferencesTests.swift` 的 `preferencesDefaults` 測試主體最後(`#expect(p.autoCheckUpdates)` 之後)加:

```swift
    #expect(!p.hasSeenOnboarding)
```

在 `preferencesRoundTrip` 測試裡,`p1.autoCheckUpdates = false` 之後加 `p1.hasSeenOnboarding = true`;測試尾端驗證區(`#expect(p2...)` 群)加:

```swift
    #expect(p2.hasSeenOnboarding)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter PreferencesTests 2>&1 | tail -5`
Expected: 編譯錯誤 `value of type 'Preferences' has no member 'hasSeenOnboarding'`

- [ ] **Step 3: Implement**

`Sources/PurrcastCore/Preferences.swift`:

`private enum K` 內(`autoCheckUpdates` 之後)加:

```swift
        static let hasSeenOnboarding = "hasSeenOnboarding"
```

`@Published var autoCheckUpdates` 那行之後加:

```swift
    @Published var hasSeenOnboarding: Bool { didSet { defaults.set(hasSeenOnboarding, forKey: K.hasSeenOnboarding) } }
```

`init` 裡 `autoCheckUpdates = ...` 之後加:

```swift
        hasSeenOnboarding = defaults.object(forKey: K.hasSeenOnboarding) as? Bool ?? false
```

(不加進 `copyLegacyDefaults` 清單——ScreenMac 時代沒有這個 key。)

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter PreferencesTests 2>&1 | tail -5`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/PurrcastCore/Preferences.swift Tests/PurrcastCoreTests/PreferencesTests.swift
git commit -m "feat: hasSeenOnboarding preference"
```

---

### Task 2: L10n onboarding keys

**Files:**
- Modify: `Sources/PurrcastCore/L10n.swift`

`L10n.Key` 是 exhaustive switch,新 case 加入後 zh/en 沒補翻譯就編譯錯誤,這就是測試機制(既有 `L10nTests` 會掃 allCases)。

- [ ] **Step 1: Add keys**

`enum Key` 內 `case countdownToggle` 之後加:

```swift
        case onboardingTitle, onboardingBack, onboardingNext, onboardingStart, obReplay
        case obWelcomeTitle, obWelcomeBody
        case obPermissionsTitle, obPermissionsBody
        case obScreenPermission, obMicPermission
        case obStatusGranted, obStatusDenied, obStatusNotAsked
        case obGrantScreen, obAllowMic, obRelaunch, obRelaunchHint
        case obRecordTitle, obRecordBody
        case obZoomTitle, obZoomBody
        case obStudioTitle, obStudioBody
        case obDoneTitle, obDoneBody, obManualLink
```

- [ ] **Step 2: Add zh translations**

`private static func zh(_ key: Key)` 的 switch 內 `case .countdownToggle` 之後加:

```swift
        case .onboardingTitle: return "功能導覽"
        case .onboardingBack: return "上一步"
        case .onboardingNext: return "下一步"
        case .onboardingStart: return "開始使用"
        case .obReplay: return "功能導覽"
        case .obWelcomeTitle: return "歡迎使用 Purrcast"
        case .obWelcomeBody: return "住在選單列的錄影貓:錄螢幕、自動變焦、匯出分享——全部在你的 Mac 上完成。"
        case .obPermissionsTitle: return "先把權限準備好"
        case .obPermissionsBody: return "螢幕錄製是必要權限;麥克風只在要收音時需要。"
        case .obScreenPermission: return "螢幕錄製"
        case .obMicPermission: return "麥克風"
        case .obStatusGranted: return "已授權"
        case .obStatusDenied: return "未授權"
        case .obStatusNotAsked: return "尚未詢問"
        case .obGrantScreen: return "前往授權"
        case .obAllowMic: return "允許"
        case .obRelaunch: return "重新啟動 Purrcast"
        case .obRelaunchHint: return "授權後要重新啟動才會生效。"
        case .obRecordTitle: return "三種來源,一顆熱鍵"
        case .obRecordBody: return "面板可錄全螢幕、視窗或區域;在任何地方按 %@ 直接開錄。開始前會倒數 3-2-1,點選單列計時器即可停止。"
        case .obZoomTitle: return "點擊就是運鏡"
        case .obZoomBody: return "錄影中的每次點擊都會記錄成關鍵影格,事後一鍵變成平滑推近。按一下 %@ 推近游標並停留,再按一下拉遠。原始檔永遠不動。"
        case .obStudioTitle: return "Zoom Studio 精修"
        case .obStudioBody: return "即時預覽變焦效果;時間軸上圓點是點擊、色塊是手動變焦,逐段調整啟用/倍率/停留,再 Render 成 MOV、MP4 或 GIF。"
        case .obDoneTitle: return "準備好了!"
        case .obDoneBody: return "隨時按 %@ 開錄、%@ 手動變焦。想重看這份導覽,到 設定 ▸ 關於。"
        case .obManualLink: return "使用手冊"
```

- [ ] **Step 3: Add en translations**

`private static func en(_ key: Key)` 的 switch 內 `case .countdownToggle` 之後加:

```swift
        case .onboardingTitle: return "Welcome to Purrcast"
        case .onboardingBack: return "Back"
        case .onboardingNext: return "Next"
        case .onboardingStart: return "Get Started"
        case .obReplay: return "Feature Tour"
        case .obWelcomeTitle: return "Welcome to Purrcast"
        case .obWelcomeBody: return "The recording cat in your menu bar: capture, auto-zoom, export — all on your Mac."
        case .obPermissionsTitle: return "Set up permissions"
        case .obPermissionsBody: return "Screen Recording is required; Microphone only if you want voice-over."
        case .obScreenPermission: return "Screen Recording"
        case .obMicPermission: return "Microphone"
        case .obStatusGranted: return "Granted"
        case .obStatusDenied: return "Not granted"
        case .obStatusNotAsked: return "Not asked yet"
        case .obGrantScreen: return "Grant…"
        case .obAllowMic: return "Allow"
        case .obRelaunch: return "Relaunch Purrcast"
        case .obRelaunchHint: return "Grants take effect after a relaunch."
        case .obRecordTitle: return "Three sources, one hotkey"
        case .obRecordBody: return "Record the full screen, a window, or a region from the panel — or press %@ anywhere. A 3-2-1 countdown runs first; click the menu-bar timer to stop."
        case .obZoomTitle: return "Clicks become camera moves"
        case .obZoomBody: return "Every click while recording is logged as a keyframe and becomes a smooth punch-in afterward. Tap %@ to zoom to the cursor and stay; tap again to zoom out. The original file is never touched."
        case .obStudioTitle: return "Fine-tune in Zoom Studio"
        case .obStudioBody: return "Preview zooms live. On the timeline, dots are clicks and blocks are manual zooms — tune enable, scale, and hold per segment, then render MOV, MP4, or GIF."
        case .obDoneTitle: return "You're all set!"
        case .obDoneBody: return "Press %@ to record, %@ for manual zoom. Replay this tour from Settings ▸ About."
        case .obManualLink: return "User Manual"
```

- [ ] **Step 4: Run tests**

Run: `swift test --filter L10nTests 2>&1 | tail -5`
Expected: PASS(编譯通過即代表 zh/en 都齊;L10nTests 掃 allCases 非空)

- [ ] **Step 5: Commit**

```bash
git add Sources/PurrcastCore/L10n.swift
git commit -m "feat: onboarding strings (zh/en)"
```

---

### Task 3: 大貓插圖進 resource bundle

**Files:**
- Modify: `Scripts/make-icons.py`、`Package.swift`、`Sources/PurrcastCore/Icons.swift`
- Test: `Tests/PurrcastCoreTests/IconsTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/PurrcastCoreTests/IconsTests.swift` 加:

```swift
@Test func illustrationLoadsFromBundle() {
    let img = Icons.illustration(named: "cat-idle-large", height: 100)
    #expect(img != nil)
    #expect(img?.size.height == 100)
    #expect(Icons.illustration(named: "no-such-art", height: 100) == nil)
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter IconsTests 2>&1 | tail -5`
Expected: 編譯錯誤 `type 'Icons' has no member 'illustration'`

- [ ] **Step 3: make-icons.py 雙路輸出**

`Scripts/make-icons.py` 的 `make_large` 改成(同一張圖同時存 Assets 與 Resources):

```python
def make_large(src_name: str, out_name: str, target_h: int = 480):
    """Large transparent crop of the source art (README/marketing + onboarding)."""
    img = crop_content(remove_border_white(Image.open(os.path.join(SRC, src_name))), pad=12)
    scale = target_h / img.height
    img = img.resize((max(1, round(img.width * scale)), target_h), Image.LANCZOS)
    for out_dir in (OUT_ASSETS, OUT_RES):
        img.save(os.path.join(out_dir, out_name))
    print(f"{out_name}: {img.width}x{img.height}")
```

Run: `python3 Scripts/make-icons.py`
Expected: 輸出含 `cat-idle-large.png: 439x480`、`cat-recording-large.png: 520x480`,且 `Sources/PurrcastCore/Resources/` 出現兩張 PNG(`ls Sources/PurrcastCore/Resources/`)。

- [ ] **Step 4: Package.swift 資源宣告**

`resources:` 陣列(menubar-recording 之後)加:

```swift
                // Full-size cat art for the onboarding tour.
                .copy("Resources/cat-idle-large.png"),
                .copy("Resources/cat-recording-large.png")
```

- [ ] **Step 5: Icons.illustration helper**

`Sources/PurrcastCore/Icons.swift` 在 `pixelCat` 定義之後加(公開版的等比縮放載入;不設 template):

```swift
    /// Full-size illustration art from the resource bundle (onboarding pages).
    /// Returns nil instead of crashing when the bundle or file is missing.
    static func illustration(named name: String, height: CGFloat) -> NSImage? {
        guard let url = resourceBundle?.url(forResource: name, withExtension: "png"),
              let img = NSImage(contentsOf: url),
              let rep = img.representations.first else { return nil }
        img.size = NSSize(width: height * CGFloat(rep.pixelsWide) / CGFloat(rep.pixelsHigh),
                          height: height)
        return img
    }
```

- [ ] **Step 6: Run test to verify it passes**

Run: `swift test --filter IconsTests 2>&1 | tail -5`
Expected: PASS

- [ ] **Step 7: Commit**

```bash
git add Scripts/make-icons.py Package.swift Sources/PurrcastCore/Icons.swift \
        Sources/PurrcastCore/Resources/cat-idle-large.png \
        Sources/PurrcastCore/Resources/cat-recording-large.png \
        Tests/PurrcastCoreTests/IconsTests.swift
git commit -m "feat: bundle full-size cat art for onboarding"
```

---

### Task 4: OnboardingPage + Relaunch(pure logic)

**Files:**
- Create: `Sources/PurrcastCore/Onboarding.swift`(本 task 先放純邏輯,UI 在 Task 5 同檔擴充)
- Test: `Tests/PurrcastCoreTests/OnboardingTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `Tests/PurrcastCoreTests/OnboardingTests.swift`:

```swift
import Testing
import Foundation
@testable import PurrcastCore

@Test func onboardingHasSixPagesInOrder() {
    #expect(OnboardingPage.allCases.count == 6)
    #expect(OnboardingPage.allCases.first == .welcome)
    #expect(OnboardingPage.allCases[1] == .permissions)
    #expect(OnboardingPage.allCases.last == .done)
}

@Test func relaunchCommandWaitsThenOpens() {
    let cmd = Relaunch.command(bundlePath: "/Applications/Purrcast.app")
    #expect(cmd == "sleep 0.5; /usr/bin/open -n '/Applications/Purrcast.app'")
}

@Test func relaunchCommandEscapesSingleQuotes() {
    let cmd = Relaunch.command(bundlePath: "/tmp/Purr'cast.app")
    #expect(cmd.contains("'/tmp/Purr'\\''cast.app'"))
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter OnboardingTests 2>&1 | tail -5`
Expected: 編譯錯誤 `cannot find 'OnboardingPage' in scope`

- [ ] **Step 3: Implement**

Create `Sources/PurrcastCore/Onboarding.swift`:

```swift
import AppKit

/// The six tour pages, in presentation order.
enum OnboardingPage: Int, CaseIterable {
    case welcome, permissions, recording, zoom, studio, done

    var titleKey: L10n.Key {
        switch self {
        case .welcome: return .obWelcomeTitle
        case .permissions: return .obPermissionsTitle
        case .recording: return .obRecordTitle
        case .zoom: return .obZoomTitle
        case .studio: return .obStudioTitle
        case .done: return .obDoneTitle
        }
    }
}

/// Relaunches the app: a detached shell waits out our termination, then
/// re-opens the bundle. Sleep first — `open -n` while the old instance is
/// mid-exit can race it for the status item.
enum Relaunch {
    /// Pure builder so the escaping is unit-testable.
    static func command(bundlePath: String) -> String {
        let escaped = bundlePath.replacingOccurrences(of: "'", with: "'\\''")
        return "sleep 0.5; /usr/bin/open -n '\(escaped)'"
    }

    static func perform() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command(bundlePath: Bundle.main.bundlePath)]
        try? p.run()
        NSApp.terminate(nil)
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter OnboardingTests 2>&1 | tail -5`
Expected: 3 tests PASS

- [ ] **Step 5: Commit**

```bash
git add Sources/PurrcastCore/Onboarding.swift Tests/PurrcastCoreTests/OnboardingTests.swift
git commit -m "feat: onboarding page model and relaunch builder"
```

---

### Task 5: OnboardingView + window controller(UI)

**Files:**
- Modify: `Sources/PurrcastCore/Onboarding.swift`(接在 Task 4 內容之後)

無新單元測試(SwiftUI 視圖);驗收靠編譯 + Task 7 視覺 QA。

- [ ] **Step 1: Implement window controller + view**

在 `Sources/PurrcastCore/Onboarding.swift` 檔案頂部 import 區改為:

```swift
import AppKit
import SwiftUI
import AVFoundation
import CoreGraphics
```

檔尾加:

```swift
/// Singleton window host for the onboarding tour (mirrors SettingsWindowController).
@MainActor
final class OnboardingWindowController {
    static let shared = OnboardingWindowController()
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: OnboardingView(close: { [weak self] in
                self?.window?.close()
            }))
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
            // Closing — via Get Started OR the close button — marks the tour seen.
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                Preferences.shared.hasSeenOnboarding = true
            }
        }
        window?.title = L10n.t(.onboardingTitle)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Six-page tour: content area + back/dots/next bar.
struct OnboardingView: View {
    @ObservedObject private var prefs = Preferences.shared
    @State private var index = 0
    let close: () -> Void

    private var page: OnboardingPage { OnboardingPage.allCases[index] }
    private var isLast: Bool { index == OnboardingPage.allCases.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(EdgeInsets(top: 20, leading: 36, bottom: 8, trailing: 36))
            bottomBar
        }
        .frame(width: 520, height: 420)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .welcome:
            pageLayout(art: "cat-idle-large", artHeight: 170,
                       body: L10n.t(.obWelcomeBody))
        case .permissions:
            PermissionsPageView()
        case .recording:
            pageLayout(art: "cat-recording-large", artHeight: 150,
                       body: L10n.t(.obRecordBody, prefs.recordHotKey.display))
        case .zoom:
            pageLayout(badge: prefs.manualZoomHotKey.display,
                       body: L10n.t(.obZoomBody, prefs.manualZoomHotKey.display))
        case .studio:
            pageLayout(chips: ["MOV", "MP4", "GIF"],
                       body: L10n.t(.obStudioBody))
        case .done:
            VStack(spacing: 14) {
                artView("cat-idle-large", height: 120)
                title
                Text(L10n.t(.obDoneBody, prefs.recordHotKey.display,
                            prefs.manualZoomHotKey.display))
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 24) {
                    Link(L10n.t(.obManualLink),
                         destination: URL(string: "https://github.com/zhiii0x/Purrcast/blob/main/docs/manual.md")!)
                    Link("GitHub",
                         destination: URL(string: "https://github.com/zhiii0x/Purrcast")!)
                }
                .font(.system(size: 12))
            }
        }
    }

    private var title: some View {
        Text(L10n.t(page.titleKey)).font(.title2).bold()
    }

    /// Standard page: optional illustration / hotkey badge / format chips,
    /// then title + body.
    private func pageLayout(art: String? = nil, artHeight: CGFloat = 150,
                            badge: String? = nil, chips: [String]? = nil,
                            body: String) -> some View {
        VStack(spacing: 14) {
            if let art { artView(art, height: artHeight) }
            if let badge {
                Text(badge)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 30)
            }
            if let chips {
                HStack(spacing: 10) {
                    ForEach(chips, id: \.self) { chip in
                        Text(chip)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.top, 40)
            }
            title
            Text(body)
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func artView(_ name: String, height: CGFloat) -> some View {
        if let art = Icons.illustration(named: name, height: height) {
            Image(nsImage: art)
        }
    }

    private var bottomBar: some View {
        HStack {
            Button(L10n.t(.onboardingBack)) { index -= 1 }
                .opacity(index == 0 ? 0 : 1)
                .disabled(index == 0)
            Spacer()
            HStack(spacing: 7) {
                ForEach(0..<OnboardingPage.allCases.count, id: \.self) { i in
                    Circle()
                        .fill(i == index ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 7, height: 7)
                }
            }
            Spacer()
            Button(isLast ? L10n.t(.onboardingStart) : L10n.t(.onboardingNext)) {
                if isLast { close() } else { index += 1 }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(EdgeInsets(top: 10, leading: 20, bottom: 14, trailing: 20))
    }
}

/// Live permission status for the interactive permissions page.
struct PermissionStatus {
    var screen: Bool
    var mic: AVAuthorizationStatus

    static func current() -> PermissionStatus {
        PermissionStatus(screen: CGPreflightScreenCaptureAccess(),
                         mic: AVCaptureDevice.authorizationStatus(for: .audio))
    }
}

/// Interactive permissions page: live ✓/✗ rows (1s poll while visible),
/// grant buttons, and the always-available relaunch escape hatch.
private struct PermissionsPageView: View {
    @State private var status = PermissionStatus.current()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 14) {
            Text(L10n.t(.obPermissionsTitle)).font(.title2).bold()
                .padding(.top, 12)
            Text(L10n.t(.obPermissionsBody))
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                row(name: L10n.t(.obScreenPermission), granted: status.screen,
                    statusText: status.screen ? L10n.t(.obStatusGranted) : L10n.t(.obStatusDenied)) {
                    if !status.screen {
                        Button(L10n.t(.obGrantScreen)) {
                            CGRequestScreenCaptureAccess()
                            openPrivacyPane("Privacy_ScreenCapture")
                        }
                        .controlSize(.small)
                    }
                }
                row(name: L10n.t(.obMicPermission), granted: status.mic == .authorized,
                    statusText: micStatusText) {
                    if status.mic == .notDetermined {
                        Button(L10n.t(.obAllowMic)) {
                            AVCaptureDevice.requestAccess(for: .audio) { _ in }
                        }
                        .controlSize(.small)
                    } else if status.mic != .authorized {
                        Button(L10n.t(.obGrantScreen)) { openPrivacyPane("Privacy_Microphone") }
                            .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 8)

            Divider().padding(.horizontal, 20)
            HStack(spacing: 10) {
                Text(L10n.t(.obRelaunchHint))
                    .font(.footnote).foregroundStyle(.secondary)
                Button(L10n.t(.obRelaunch)) { Relaunch.perform() }
                    .controlSize(.small)
            }
        }
        .onReceive(timer) { _ in status = .current() }
    }

    private var micStatusText: String {
        switch status.mic {
        case .authorized: return L10n.t(.obStatusGranted)
        case .notDetermined: return L10n.t(.obStatusNotAsked)
        default: return L10n.t(.obStatusDenied)
        }
    }

    private func row(name: String, granted: Bool, statusText: String,
                     @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(granted ? Color.green : Color.red.opacity(0.85))
                .frame(width: 9, height: 9)
            Text(name).font(.system(size: 13, weight: .medium))
            Spacer()
            Text(statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            action()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }

    private func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
```

- [ ] **Step 2: Build + full test run**

Run: `swift build 2>&1 | tail -3 && swift test 2>&1 | tail -3`
Expected: Build complete;全部測試 PASS

- [ ] **Step 3: Commit**

```bash
git add Sources/PurrcastCore/Onboarding.swift
git commit -m "feat: onboarding tour window with interactive permissions page"
```

---

### Task 6: 整合——首次啟動觸發、debug hook、關於 tab 入口

**Files:**
- Modify: `Sources/PurrcastCore/AppMain.swift`、`Sources/PurrcastCore/SettingsView.swift`

- [ ] **Step 1: AppMain 觸發**

`AppMain.swift` 的 `applicationDidFinishLaunching` 裡,`PURRCAST_OPEN_SETTINGS` hook 區塊之後、`PURRCAST_AUTOSTART` 區塊之前,加:

```swift
        // Debug hook: force the onboarding tour open on launch (UI inspection).
        // First launch: show it for real. Suppressed under AUTOSTART so e2e
        // capture runs stay deterministic.
        let env = ProcessInfo.processInfo.environment
        if env["PURRCAST_OPEN_ONBOARDING"] != nil
            || (!Preferences.shared.hasSeenOnboarding && env["PURRCAST_AUTOSTART"] == nil) {
            OnboardingWindowController.shared.show()
        }
```

- [ ] **Step 2: SettingsView 關於 tab 按鈕**

`SettingsView.swift` `aboutTab` 裡,把 `HStack(spacing: 12) {` 開頭的更新列改成在最前面加一顆導覽按鈕:

```swift
            HStack(spacing: 12) {
                Button(L10n.t(.obReplay)) { OnboardingWindowController.shared.show() }
                    .controlSize(.small)
                // No update infrastructure yet — a local build IS the latest, so
                // the button truthfully reports up-to-date; autoCheckUpdates
                // persists for future wiring.
                Button(L10n.t(.checkUpdate)) { checkedForUpdates = true }
                    .controlSize(.small)
                if checkedForUpdates {
                    Text(L10n.t(.upToDate))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Toggle(L10n.t(.autoCheckUpdate), isOn: $prefs.autoCheckUpdates)
                    .toggleStyle(.checkbox).font(.system(size: 11))
            }
```

- [ ] **Step 3: Build + full test run**

Run: `swift build 2>&1 | tail -3 && swift test 2>&1 | tail -3`
Expected: Build complete;全部測試 PASS

- [ ] **Step 4: Commit**

```bash
git add Sources/PurrcastCore/AppMain.swift Sources/PurrcastCore/SettingsView.swift
git commit -m "feat: show onboarding on first launch, replay from About"
```

---

### Task 7: 打包與視覺驗證

**Files:**
- 無程式碼變更(驗證 task;發現問題就修在對應檔案)

- [ ] **Step 1: Bundle**

Run: `./Scripts/bundle.sh 2>&1 | tail -2`
Expected: `OK: built build/Purrcast.app`

- [ ] **Step 2: 啟動並逐頁視覺檢查**

```bash
pkill -x Purrcast; sleep 1
PURRCAST_OPEN_ONBOARDING=1 open -n build/Purrcast.app
```

驗收清單(coordinator 逐頁截圖 onboarding 視窗本身——不做全螢幕擷取;下一頁用 accessibility 按「下一步」):

- 六頁齊全、順序正確,頁點指示同步
- 第 1/3/6 頁貓咪插圖清晰(非模糊小圖)
- 第 2 頁:兩列權限即時狀態、按鈕依狀態出現、重啟按鈕常駐
- 第 3/4/6 頁熱鍵顯示與 設定 ▸ 快捷鍵 當下值一致
- 「上一步」第一頁隱藏;最後一頁按鈕變「開始使用」,按下關窗
- 語言切到 English 後重開,全部字串變英文
- 關窗後重啟 app(無 hook):不再自動出現;設定 ▸ 關於 ▸ 功能導覽 可重開

- [ ] **Step 3: 收尾**

全部通過後不需額外 commit(Task 6 已是最後程式碼變更);若驗收有修正,修正處各自 commit(不加 trailer)。

---

## Self-Review

- Spec 覆蓋:六頁 ✓(Task 4/5)、互動權限 ✓(Task 5)、重啟 ✓(Task 4/5)、首次觸發+hook ✓(Task 6)、關於入口 ✓(Task 6)、標記 ✓(Task 1 + Task 5 willClose)、L10n ✓(Task 2)、資源 ✓(Task 3)、測試 ✓(Tasks 1/3/4)、視覺 QA ✓(Task 7)。
- Placeholder:無。
- 型別一致:`OnboardingPage.titleKey`、`Relaunch.command(bundlePath:)`、`Icons.illustration(named:height:)`、`Preferences.hasSeenOnboarding` 在各 task 間名稱一致。
