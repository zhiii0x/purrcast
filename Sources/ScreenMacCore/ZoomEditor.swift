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
    @Published var thumbnails: [Int: NSImage] = [:]
    @Published var renderState: RenderState = .idle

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

        loadThumbnails()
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
            NSLog("[ScreenMac] failed to save zoom sidecar: \(error)")
        }
    }

    private func loadThumbnails() {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: recording))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 320, height: 180)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        let targets = segments.map { (id: $0.id, time: $0.start) }
        Task { [weak self] in
            for t in targets {
                guard let self else { return }
                let time = CMTime(seconds: max(0.05, t.time), preferredTimescale: 600)
                if let cg = try? await gen.image(at: time).image {
                    self.thumbnails[t.id] = NSImage(cgImage: cg, size: .zero)
                }
            }
        }
    }

    func render() {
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
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
            // The model's autosave is debounced — flush on close so an edit
            // made just before closing (or quitting) isn't lost.
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model?.flushPendingSave() }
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

    var body: some View {
        VStack(spacing: 0) {
            if model.segments.isEmpty {
                Spacer()
                Text(L10n.t(.noKeyframes))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($model.segments) { $seg in
                            SegmentRow(segment: $seg,
                                       thumbnail: model.thumbnails[seg.id])
                        }
                    }
                    .padding(14)
                }
            }
            Divider()
            bottomBar
        }
        .frame(width: 560, height: 420)
    }

    @ViewBuilder private var bottomBar: some View {
        HStack(spacing: 10) {
            switch model.renderState {
            case .idle:
                Spacer()
            case .rendering(let fraction):
                ProgressView(value: fraction).controlSize(.small)
                Text("\(Int(fraction * 100))%")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
            case .failed(let message):
                Text("\(L10n.t(.zoomFailed)): \(message)")
                    .font(.caption).foregroundStyle(.red).lineLimit(1)
                Spacer()
            }
            Button(L10n.t(.renderButton)) { model.render() }
                .keyboardShortcut(.defaultAction)
                .disabled({ if case .rendering = model.renderState { return true }
                            return model.segments.isEmpty }())
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    }
}

/// One segment row: thumbnail + zoom-region box, enable toggle, type/time,
/// scale + hold sliders.
private struct SegmentRow: View {
    @Binding var segment: ZoomSegment
    let thumbnail: NSImage?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnailView
            Toggle("", isOn: $segment.enabled)
                .toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(L10n.t(segment.kind == .click ? .segmentClick : .segmentManual))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(segment.kind == .click
                                    ? AnyShapeStyle(.quaternary)
                                    : AnyShapeStyle(.tint.opacity(0.3)),
                                    in: RoundedRectangle(cornerRadius: 4))
                    Text(timeLabel)
                        .font(.system(size: 12)).monospacedDigit()
                }
                slider($segment.scale, 1.0...2.5,
                       display: String(format: "%.1f×", segment.scale))
                if segment.kind == .click {
                    slider($segment.hold, 0.5...4.0,
                           display: String(format: "%.1fs", segment.hold))
                }
            }
            .opacity(segment.enabled ? 1 : 0.4)
        }
        .padding(10)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var timeLabel: String {
        if segment.kind == .manual {
            let end = segment.end.map(Self.mmss) ?? L10n.t(.segmentToEnd)
            return "\(Self.mmss(segment.start))–\(end)"
        }
        return Self.mmss(segment.start)
    }

    private func slider(_ value: Binding<Double>,
                        _ range: ClosedRange<Double>, display: String) -> some View {
        HStack(spacing: 8) {
            Slider(value: value, in: range)
                .controlSize(.small)
                .disabled(!segment.enabled)
            Text(display)
                .font(.system(size: 11)).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var thumbnailView: some View {
        ZStack {
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
            }
            // Zoom-region box: the visible area after punching in — 1/scale of
            // the frame, placed by the renderer's fixed-point geometry (always
            // in-bounds for focus ∈ [0,1], scale ≥ 1 — no clamping needed).
            GeometryReader { geo in
                let w = geo.size.width / segment.scale
                let h = geo.size.height / segment.scale
                // Fixed-point zoom (matches ZoomRenderer.transform): the focus
                // pixel keeps its own position, so the visible window's centre
                // is focus·(1 − 1/scale) + frame/(2·scale) — NOT the focus.
                let cx = segment.focus.x * geo.size.width * (1 - 1 / segment.scale) + w / 2
                let cy = segment.focus.y * geo.size.height * (1 - 1 / segment.scale) + h / 2
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(.orange, lineWidth: 1.5)
                    .frame(width: w, height: h)
                    .position(x: cx, y: cy)
                    .opacity(segment.enabled ? 1 : 0.3)
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
