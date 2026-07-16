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
    private var saveCancellable: AnyCancellable?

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

        // Persist edits as they happen; debounce so slider drags don't write
        // the file on every tick.
        saveCancellable = $segments
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] segs in self?.save(segs) }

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

    /// Synchronously write the current segment edits to disk, bypassing the
    /// debounce — render() calls this so the renderer (which re-reads the
    /// sidecar file) never sees a stale, pre-edit state. The debounced sink
    /// firing later with identical data is a harmless idempotent rewrite.
    func flushPendingSave() {
        save(segments)
    }

    private func save(_ segs: [ZoomSegment]) {
        keyframes = Self.apply(segments: segs, to: keyframes)
        do {
            let data = try JSONEncoder().encode(keyframes)
            try data.write(to: sidecarURL)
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
                let time = CMTime(seconds: max(0.05, t.time), preferredTimescale: 600)
                if let cg = try? await gen.image(at: time).image {
                    guard let self else { return }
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
