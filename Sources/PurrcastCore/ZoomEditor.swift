import SwiftUI
import AVFoundation
import AppKit
import Combine

/// One editable zoom segment — a transient click punch-in or a sustained
/// manual zin→zout pair. `id`/`zoutIndex` are indices into the sidecar array.
struct ZoomSegment: Identifiable {
    enum Kind { case click, manual }
    let id: Int
    let kind: Kind
    let start: Double
    let end: Double?          // manual only; nil = recording ended zoomed-in
    let focus: CGPoint        // normalized, top-left origin
    var enabled: Bool
    var scale: Double
    var hold: Double          // clicks only
    let zoutIndex: Int?
}

/// Loads a recording's zoom sidecar into editable segments, saves edits back
/// immediately (debounced), and drives the final render.
@MainActor
final class ZoomEditorModel: ObservableObject {
    enum RenderState: Equatable {
        case idle
        case rendering(Double)
        case failed(String)
    }

    let recording: URL
    @Published var segments: [ZoomSegment] = []
    @Published var renderState: RenderState = .idle
    @Published var duration: Double = 0
    @Published var selectedSegmentID: Int?
    @Published var currentTime: Double = 0

    private var keyframes: [ClickLogger.Keyframe] = []
    private var cancellables: Set<AnyCancellable> = []
    /// True while an edit hasn't reached disk yet — set on any segment change,
    /// cleared by a successful save. Lets flushPendingSave() be a no-op when
    /// nothing changed, so open-then-close doesn't pin current Preferences
    /// defaults into a sidecar that should keep following global prefs.
    private var pendingEdit = false

    init(recording: URL) {
        self.recording = recording
    }

    var sidecarURL: URL {
        recording.deletingPathExtension().appendingPathExtension("zoom.json")
    }

    /// Live-preview data source: the sidecar keyframes with all CURRENT
    /// (possibly not-yet-debounced-saved) segment edits applied.
    var effectiveKeyframes: [ClickLogger.Keyframe] {
        Self.apply(segments: segments, to: keyframes)
    }

    func load() {
        let prefs = Preferences.shared
        keyframes = (try? JSONDecoder().decode([ClickLogger.Keyframe].self,
                                               from: Data(contentsOf: sidecarURL))) ?? []
        segments = Self.pair(keyframes, defaultScale: prefs.zoomScale,
                             defaultHold: prefs.zoomHold)

        cancellables.removeAll()
        pendingEdit = false

        // Flag edits immediately (undebounced) so a flush can tell a real
        // pending edit from an untouched model.
        $segments
            .dropFirst()
            .sink { [weak self] _ in self?.pendingEdit = true }
            .store(in: &cancellables)

        // Persist edits as they happen; debounce so slider drags don't write
        // the file on every tick.
        $segments
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] segs in self?.save(segs) }
            .store(in: &cancellables)

        Task { [weak self] in
            guard let self else { return }
            let d = (try? await AVURLAsset(url: recording).load(.duration).seconds) ?? 0
            self.duration = d.isFinite ? d : 0
        }
    }

    /// Pure pairing: clicks become one segment each; zin opens a manual
    /// segment closed by the next zout (unclosed zin runs to the end).
    nonisolated static func pair(_ keyframes: [ClickLogger.Keyframe],
                                 defaultScale: Double, defaultHold: Double) -> [ZoomSegment] {
        var segments: [ZoomSegment] = []
        var pendingZin: (index: Int, kf: ClickLogger.Keyframe)?

        for (i, k) in keyframes.enumerated() {
            switch k.kind {
            case "zin":
                if pendingZin == nil { pendingZin = (i, k) }
            case "zout":
                if let zin = pendingZin {
                    segments.append(ZoomSegment(
                        id: zin.index, kind: .manual, start: zin.kf.time, end: k.time,
                        focus: CGPoint(x: zin.kf.x, y: zin.kf.y),
                        enabled: zin.kf.isEnabled,
                        scale: zin.kf.scale ?? defaultScale,
                        hold: defaultHold, zoutIndex: i))
                    pendingZin = nil
                }
            default:
                segments.append(ZoomSegment(
                    id: i, kind: .click, start: k.time, end: nil,
                    focus: CGPoint(x: k.x, y: k.y),
                    enabled: k.isEnabled,
                    scale: k.scale ?? defaultScale,
                    hold: k.hold ?? defaultHold, zoutIndex: nil))
            }
        }
        if let zin = pendingZin {
            segments.append(ZoomSegment(
                id: zin.index, kind: .manual, start: zin.kf.time, end: nil,
                focus: CGPoint(x: zin.kf.x, y: zin.kf.y),
                enabled: zin.kf.isEnabled,
                scale: zin.kf.scale ?? defaultScale,
                hold: defaultHold, zoutIndex: nil))
        }
        return segments.sorted { $0.start < $1.start }
    }

    /// Pure inverse of `pair`: write segment edits onto the keyframe array
    /// (zout mirrors its zin's enabled state).
    nonisolated static func apply(segments: [ZoomSegment],
                                  to keyframes: [ClickLogger.Keyframe]) -> [ClickLogger.Keyframe] {
        var out = keyframes
        for seg in segments {
            guard out.indices.contains(seg.id) else { continue }
            out[seg.id].enabled = seg.enabled
            out[seg.id].scale = seg.scale
            if seg.kind == .click { out[seg.id].hold = seg.hold }
            if let zi = seg.zoutIndex, out.indices.contains(zi) {
                out[zi].enabled = seg.enabled
            }
        }
        return out
    }

    /// Pure deletion: drops the segment's keyframe indices (zin AND zout for a
    /// manual pair) from the array. Indices shift, so callers must re-`pair`.
    nonisolated static func removing(segment: ZoomSegment,
                                     from keyframes: [ClickLogger.Keyframe]) -> [ClickLogger.Keyframe] {
        var doomed: Set<Int> = [segment.id]
        if let zi = segment.zoutIndex { doomed.insert(zi) }
        return keyframes.enumerated()
            .filter { !doomed.contains($0.offset) }
            .map(\.element)
    }

    /// Permanently removes the selected segment from the sidecar — unlike the
    /// enabled toggle, the point disappears from the timeline entirely.
    func deleteSelectedSegment() {
        guard let id = selectedSegmentID,
              let segment = segments.first(where: { $0.id == id }) else { return }
        // Bake current inspector edits in first so the other segments' tweaks
        // survive the re-pair below.
        keyframes = Self.apply(segments: segments, to: keyframes)
        keyframes = Self.removing(segment: segment, from: keyframes)
        selectedSegmentID = nil
        let prefs = Preferences.shared
        // Reassigning segments trips the $segments sinks: pendingEdit + the
        // debounced save persist the deletion like any other edit.
        segments = Self.pair(keyframes, defaultScale: prefs.zoomScale,
                             defaultHold: prefs.zoomHold)
    }

    /// Synchronously write any pending segment edits to disk, bypassing the
    /// debounce — render() calls this so the renderer (which re-reads the
    /// sidecar file) never sees a stale, pre-edit state. No-op when nothing
    /// changed (an unconditional write would pin defaults; see pendingEdit).
    /// The debounced sink firing later with identical data is a harmless
    /// idempotent rewrite.
    func flushPendingSave() {
        guard pendingEdit else { return }
        save(segments)
    }

    private func save(_ segs: [ZoomSegment]) {
        keyframes = Self.apply(segments: segs, to: keyframes)
        do {
            let data = try JSONEncoder().encode(keyframes)
            try data.write(to: sidecarURL)
            pendingEdit = false
        } catch {
            NSLog("[Purrcast] failed to save zoom sidecar: \(error)")
        }
    }

    func render(format: ZoomRenderer.ExportFormat = .mov) {
        if case .rendering = renderState { return }
        flushPendingSave()   // renderer re-reads the sidecar; debounced save may be pending
        renderState = .rendering(0)
        let recording = recording
        let onProgress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in
                guard let self, case .rendering = self.renderState else { return }
                self.renderState = .rendering(fraction)
            }
        }
        Task { [weak self] in
            do {
                let out = try await ZoomRenderer.render(recording: recording,
                                                        format: format,
                                                        onProgress: onProgress)
                guard let self else { return }
                self.renderState = .idle
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } catch {
                self?.renderState = .failed(error.localizedDescription)
            }
        }
    }
}

/// Singleton window host — same pattern as SettingsWindowController.
@MainActor
final class ZoomEditorWindowController {
    static let shared = ZoomEditorWindowController()
    private var window: NSWindow?
    private var model: ZoomEditorModel?
    private var closeObserver: NSObjectProtocol?

    func show(recording: URL) {
        // Swapping in a new model drops the outgoing one (cancelling its
        // debounce timer) — flush so an edit made just before reopening for
        // another recording isn't lost.
        model?.flushPendingSave()
        let model = ZoomEditorModel(recording: recording)
        self.model = model
        model.load()
        let host = NSHostingController(rootView: ZoomEditorView(model: model))
        if window == nil {
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 720, height: 540))
            w.center()
            window = w
            // The model's autosave is debounced — flush on close so an edit
            // made just before closing (or quitting) isn't lost.
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.model?.flushPendingSave()
                    // Detach the SwiftUI content so onDisappear fires and the
                    // preview engine shuts down (window close doesn't release the
                    // contentViewController on its own — isReleasedWhenClosed is
                    // false and the app can idle for days).
                    self?.window?.contentViewController = nil
                }
            }
        } else {
            window?.contentViewController = host
        }
        window?.title = "\(L10n.t(.zoomEditorTitle)) — \(recording.lastPathComponent)"
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct ZoomEditorView: View {
    @ObservedObject var model: ZoomEditorModel
    @StateObject private var engine: PreviewEngine
    @State private var exportFormat: ZoomRenderer.ExportFormat = .mov

    init(model: ZoomEditorModel) {
        self.model = model
        _engine = StateObject(wrappedValue: PreviewEngine(model: model))
    }

    var body: some View {
        VStack(spacing: 0) {
            PlayerPreviewView(engine: engine)
                .frame(minHeight: 280, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) { zoomBadge }

            controls
            TimelineView(model: model,
                         currentTime: engine.currentTime,
                         onSeek: { engine.seek(to: $0) })
                .frame(height: 64)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            Divider()
            inspectorBar
        }
        .frame(minWidth: 720, minHeight: 540)
        // @Published emits during willSet, so a synchronous refresh would read
        // the PRE-edit segments via effectiveKeyframes. The main-queue hop
        // delivers after didSet completes, so the paused preview sees the edit.
        .onReceive(model.$segments.receive(on: DispatchQueue.main)) { _ in
            engine.refreshPaused()
        }
        .onDisappear { engine.shutdown() }
    }

    @ViewBuilder private var zoomBadge: some View {
        if engine.zoomLevel > 1.01 {
            Text(String(format: "%.1f×", engine.zoomLevel))
                .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(.orange)
                .padding(8)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button(action: { engine.togglePlay() }) {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            Text("\(Self.mmss(engine.currentTime)) / \(Self.mmss(model.duration))")
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Text(L10n.t(.playPauseHint))
                .font(.system(size: 10.5)).foregroundStyle(.tertiary)
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
    }

    // MARK: - Inspector

    private var selectedIndex: Int? {
        guard let id = model.selectedSegmentID else { return nil }
        return model.segments.firstIndex { $0.id == id }
    }

    @ViewBuilder private var inspectorBar: some View {
        HStack(spacing: 12) {
            if let idx = selectedIndex {
                let binding = $model.segments[idx]
                Toggle("", isOn: binding.enabled)
                    .toggleStyle(.checkbox).labelsHidden()
                Text(L10n.t(model.segments[idx].kind == .click ? .segmentClick : .segmentManual))
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(model.segments[idx].kind == .click
                                ? AnyShapeStyle(.quaternary)
                                : AnyShapeStyle(.tint.opacity(0.3)),
                                in: RoundedRectangle(cornerRadius: 4))
                Text(timeLabel(model.segments[idx]))
                    .font(.system(size: 11)).monospacedDigit()
                inspectorSlider(binding.scale, 1.0...2.5,
                                display: String(format: "%.1f×", model.segments[idx].scale),
                                enabled: model.segments[idx].enabled)
                if model.segments[idx].kind == .click {
                    inspectorSlider(binding.hold, 0.5...4.0,
                                    display: String(format: "%.1fs", model.segments[idx].hold),
                                    enabled: model.segments[idx].enabled)
                }
                Button(action: { model.deleteSelectedSegment() }) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(L10n.t(.deleteSegment))
                .keyboardShortcut(.delete, modifiers: [])
            } else {
                Text(model.segments.isEmpty ? L10n.t(.noKeyframes) : L10n.t(.noSelection))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            switch model.renderState {
            case .idle: EmptyView()
            case .rendering(let fraction):
                ProgressView(value: fraction).controlSize(.small).frame(width: 90)
                Text("\(Int(fraction * 100))%")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            case .failed(let message):
                Text("\(L10n.t(.zoomFailed)): \(message)")
                    .font(.caption).foregroundStyle(.red).lineLimit(1)
            }
            Picker("", selection: $exportFormat) {
                ForEach(ZoomRenderer.ExportFormat.allCases, id: \.self) { f in
                    Text(f.rawValue.uppercased()).tag(f)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .disabled({ if case .rendering = model.renderState { return true }
                        return false }())
            Button(L10n.t(.renderButton)) { model.render(format: exportFormat) }
                .keyboardShortcut(.defaultAction)
                .disabled({ if case .rendering = model.renderState { return true }
                            return model.segments.isEmpty }())
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    }

    private func inspectorSlider(_ value: Binding<Double>, _ range: ClosedRange<Double>,
                                 display: String, enabled: Bool) -> some View {
        HStack(spacing: 6) {
            Slider(value: value, in: range)
                .controlSize(.small).frame(width: 110)
                .disabled(!enabled)
            Text(display)
                .font(.system(size: 11)).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }

    private func timeLabel(_ seg: ZoomSegment) -> String {
        if seg.kind == .manual {
            let end = seg.end.map(Self.mmss) ?? L10n.t(.segmentToEnd)
            return "\(Self.mmss(seg.start))–\(end)"
        }
        return Self.mmss(seg.start)
    }

    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The segment track: ruler, blocks (width reacts live to hold edits),
/// playhead, click-to-select/seek.
struct TimelineView: View {
    @ObservedObject var model: ZoomEditorModel
    let currentTime: Double
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(.quinary)

                if model.duration > 0 {
                    ruler(width: width)

                    // Click lane: merged activity band (the renderer treats
                    // overlapping holds as one continuous zoom) + one dot per click.
                    let clicks = model.segments.filter { $0.kind == .click }
                    let bandIntervals = StudioTimelineMath.mergedIntervals(
                        clicks.filter(\.enabled).map {
                            (start: $0.start, end: min($0.start + $0.hold, model.duration))
                        })
                    ForEach(Array(bandIntervals.enumerated()), id: \.offset) { _, iv in
                        let x0 = iv.start / model.duration, x1 = iv.end / model.duration
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.blue.opacity(0.28))
                            .frame(width: max(3, (x1 - x0) * width), height: 10)
                            .offset(x: x0 * width, y: laneY(.click) + 4)
                    }
                    ForEach(clicks) { seg in
                        let dotX = min(max(seg.start / model.duration * width, 6), width - 6)
                        Circle()
                            .fill(seg.enabled ? Color.blue : Color.white.opacity(0.25))
                            .frame(width: 12, height: 12)
                            .overlay {
                                if model.selectedSegmentID == seg.id {
                                    Circle().strokeBorder(.orange, lineWidth: 2)
                                        .frame(width: 16, height: 16)
                                }
                            }
                            .offset(x: dotX - 6, y: laneY(.click) + 3)
                    }

                    // Manual lane: unchanged bordered blocks (width reacts live to hold/end edits).
                    ForEach(model.segments.filter { $0.kind == .manual }) { seg in
                        let f = StudioTimelineMath.blockFraction(
                            start: seg.start, end: seg.end, hold: seg.hold,
                            kind: seg.kind, duration: model.duration)
                        // Pixel floor mirrors blockFraction's shift-left trick:
                        // the 6pt minimum must not push the block past the track end.
                        let blockW = max(6, f.w * width)
                        let blockX = min(f.x * width, width - blockW)
                        RoundedRectangle(cornerRadius: 5)
                            .fill(blockColor(seg))
                            // Base border on every block so adjacent same-lane
                            // blocks show a seam instead of merging.
                            .overlay {
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
                            }
                            .overlay {
                                if model.selectedSegmentID == seg.id {
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(.orange, lineWidth: 2)
                                }
                            }
                            .frame(width: blockW, height: laneHeight)
                            .offset(x: blockX, y: laneY(seg.kind))
                    }
                    // Playhead
                    Rectangle().fill(.red)
                        .frame(width: 2)
                        .offset(x: min(max(currentTime / model.duration, 0), 1) * width)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                handleTap(at: g.location, width: width)
            })
        }
    }

    /// Vertical origin of a segment's lane: clicks in the top lane, manual
    /// segments in the bottom lane. Single source of truth for BOTH the
    /// drawing offset and the hit-test so they can't drift.
    private func laneY(_ kind: ZoomSegment.Kind) -> CGFloat {
        kind == .click ? 20 : 42
    }

    private let laneHeight: CGFloat = 18

    private func handleTap(at point: CGPoint, width: CGFloat) {
        guard model.duration > 0, width > 0 else { return }
        let time = Double(point.x / width) * model.duration
        let clickTop = laneY(.click)
        if point.y >= clickTop && point.y <= clickTop + laneHeight {
            // Click lane: the band is a merged union, not a per-click hit
            // target, so hit-test the DOTS — nearest one within 10pt wins.
            var best: (seg: ZoomSegment, dist: CGFloat)?
            for seg in model.segments where seg.kind == .click {
                let dotX = min(max(seg.start / model.duration * width, 6), width - 6)
                let dist = abs(point.x - dotX)
                if dist <= 10, best == nil || dist < best!.dist {
                    best = (seg, dist)
                }
            }
            if let best {
                model.selectedSegmentID = best.seg.id
                onSeek(best.seg.start)
                return
            }
        } else {
            // Manual lane: same block hit-test as before (topmost = last in
            // sorted order wins on overlap), using the pixel-floor geometry
            // the blocks are drawn with.
            for seg in model.segments.reversed() where seg.kind == .manual {
                let f = StudioTimelineMath.blockFraction(
                    start: seg.start, end: seg.end, hold: seg.hold,
                    kind: seg.kind, duration: model.duration)
                let blockW = max(6, f.w * width)
                let blockX = min(f.x * width, width - blockW)
                let y = laneY(seg.kind)
                if point.x >= blockX && point.x <= blockX + blockW
                    && point.y >= y && point.y <= y + laneHeight {
                    model.selectedSegmentID = seg.id
                    onSeek(seg.start)
                    return
                }
            }
        }
        onSeek(time)
    }

    private func blockColor(_ seg: ZoomSegment) -> Color {
        if !seg.enabled { return Color.white.opacity(0.18) }
        return seg.kind == .click ? Color.blue : Color(red: 0.37, green: 0.51, blue: 0.67)
    }

    @ViewBuilder private func ruler(width: CGFloat) -> some View {
        let step = StudioTimelineMath.rulerStep(duration: model.duration)
        ForEach(Array(stride(from: 0.0, through: model.duration, by: step)), id: \.self) { t in
            Text(ZoomEditorView.mmss(t))
                .font(.system(size: 8)).monospacedDigit()
                .foregroundStyle(.tertiary)
                .offset(x: (t / model.duration) * width + 3, y: 3)
        }
    }
}
