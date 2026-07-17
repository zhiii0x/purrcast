# 錄影倒數 3-2-1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:subagent-driven-development. Steps use checkbox syntax.

**Goal:** 所有錄影啟動先倒數 3→2→1(設定可關),倒數中可取消。

**Architecture:** 新 `CountdownController`(@MainActor ObservableObject:置中無邊框 panel + 每秒 Timer + Esc local monitor);`MenuBarController.beginRecording` 插入倒數階段(`useCountdown` 參數,debug hooks 跳過);`toggleRecording`/`statusButtonClicked` 倒數中改為取消。`Preferences.countdownBeforeRecording`(預設 true)+ 設定 Toggle。

**Spec:** `docs/superpowers/specs/2026-07-17-countdown-design.md`

---

### Task 1: 分支 + docs + Preferences/L10n(TDD)

- [ ] `git checkout -b feat/countdown`;commit spec+plan("docs: countdown spec + plan" + trailer)
- [ ] TDD:`PreferencesTests.preferencesDefaults` 加 `#expect(p.countdownBeforeRecording)`;`preferencesRoundTrip` 加 `p1.countdownBeforeRecording = false` 與 `#expect(!p2.countdownBeforeRecording)` → 跑測試看它失敗
- [ ] `Preferences`:K key `countdownBeforeRecording`、`@Published var countdownBeforeRecording: Bool { didSet { defaults.set(...) } }`、init 讀取(預設 true)
- [ ] `L10n`:Key `countdownToggle`;zh「開始前倒數 3 秒」/ en "Count down 3s before starting"
- [ ] `swift test` 全綠(37)→ commit "feat: countdown preference + string"(+ trailer)

### Task 2: CountdownController + 接線 + 設定 Toggle

- [ ] 新 `Sources/ScreenMacCore/CountdownController.swift`:

```swift
import SwiftUI
import AppKit

/// Fullscreen-centred 3-2-1 overlay shown before a recording starts.
/// Cancel paths: Esc (only while this app is active — local monitor),
/// or externally via cancelWithCallback() (hotkey / status-icon click).
@MainActor
final class CountdownController: ObservableObject {
    @Published private(set) var count = 3
    private var panel: NSPanel?
    private var timer: Timer?
    private var keyMonitor: Any?
    private var onFinish: (() -> Void)?
    private var onCancel: (() -> Void)?

    var isActive: Bool { panel != nil }

    func begin(seconds: Int = 3,
               onFinish: @escaping () -> Void,
               onCancel: @escaping () -> Void = {}) {
        teardown()   // defensive
        self.onFinish = onFinish
        self.onCancel = onCancel
        count = seconds
        guard let screen = NSScreen.main else { onFinish(); return }

        let size = NSSize(width: 220, height: 220)
        let origin = NSPoint(x: screen.frame.midX - size.width / 2,
                             y: screen.frame.midY - size.height / 2)
        let p = NSPanel(contentRect: NSRect(origin: origin, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .screenSaver
        p.ignoresMouseEvents = true
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: CountdownView(controller: self))
        p.orderFrontRegardless()
        panel = p

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.cancelWithCallback(); return nil }
            return e
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.step() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// External cancel (hotkey / status icon): fires onCancel.
    func cancelWithCallback() {
        let cb = onCancel
        teardown()
        cb?()
    }

    private func step() {
        count -= 1
        if count <= 0 {
            let finish = onFinish
            teardown()
            finish?()
        }
    }

    private func teardown() {
        timer?.invalidate(); timer = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel?.orderOut(nil); panel = nil
        onFinish = nil; onCancel = nil
    }
}

private struct CountdownView: View {
    @ObservedObject var controller: CountdownController

    var body: some View {
        Text("\(max(controller.count, 1))")
            .font(.system(size: 120, weight: .bold)).monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 220, height: 220)
            .background(Circle().fill(.black.opacity(0.55)))
    }
}
```

- [ ] `MenuBarController`(讀現有程式碼後套用):
  - 屬性 `private let countdown = CountdownController()`
  - `beginRecording(_ target:, useCountdown: Bool = true)`:guard 加 `!countdown.isActive`;`panel.close()` 後——`useCountdown && Preferences.shared.countdownBeforeRecording` → `countdown.begin(onFinish: { [weak self] in self?.startEngine(target) })`,否則直接 `startEngine(target)`;現有 busy+Task 內容抽成 `private func startEngine(_ target: CaptureTarget)`(guard !busy, !engine.isRecording 保留)
  - `toggleRecording()` 開頭:`if countdown.isActive { countdown.cancelWithCallback(); return }`
  - `statusButtonClicked` 開頭(busy guard 前):同上取消
  - `pickWindowAndRecord`/`pickRegionAndRecord` 的 completion 呼叫 beginRecording(預設 useCountdown: true — picker 選完後倒數 ✓,不需改)
  - debug hooks:`triggerStartForDebug` 改 `beginRecording(.fullScreen, useCountdown: false)`;`debugStartRegion` 呼叫 `beginRecording(rect target, useCountdown: false)`
- [ ] `SettingsView` 錄影分頁 Microphone Toggle 後加:`Toggle(L10n.t(.countdownToggle), isOn: $prefs.countdownBeforeRecording)`
- [ ] `swift build && swift test` 全綠 → commit "feat: 3-2-1 countdown before recording starts"(+ trailer)

### Task 3: 驗證(coordinator)

- [ ] bundle + autostart 回歸:`SCREENMAC_AUTOSTART=1 open -n`(倒數應被跳過——錄影在 ~1s 內開始,產出檔案)
- [ ] 手動(使用者):面板/⌥⌘R 啟動看到 3-2-1;倒數中再按 ⌥⌘R 取消;設定關掉後瞬開
- [ ] 合併(使用者決定)

## Self-Review

Spec 各決策行都有對應(範圍/設定/取消路徑/主螢幕顯示/autostart 例外);型別簽名一致(begin/cancelWithCallback/isActive ↔ MenuBarController 呼叫);Esc 限制(app active 時)已在程式碼註解註明。
