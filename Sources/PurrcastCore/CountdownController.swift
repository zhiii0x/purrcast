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
    /// Bumped on every begin()/teardown() so a pending tick Task from a
    /// cancelled timer can't decrement a newer countdown.
    private var generation = 0

    var isActive: Bool { panel != nil }

    /// `screen` is where the countdown appears — pass the display about to be
    /// recorded so the user is looking at the right place when capture starts.
    func begin(seconds: Int = 3,
               on screen: NSScreen? = nil,
               onFinish: @escaping () -> Void,
               onCancel: @escaping () -> Void = {}) {
        teardown()   // defensive
        guard let screen = screen ?? NSScreen.main else { onFinish(); return }
        self.onFinish = onFinish
        self.onCancel = onCancel
        count = seconds
        generation += 1
        let gen = generation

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
            Task { @MainActor in self?.step(ifGeneration: gen) }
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

    private func step(ifGeneration gen: Int) {
        guard gen == generation else { return }
        count -= 1
        if count <= 0 {
            let finish = onFinish
            teardown()
            finish?()
        }
    }

    private func teardown() {
        generation += 1   // invalidate any pending tick Tasks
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
