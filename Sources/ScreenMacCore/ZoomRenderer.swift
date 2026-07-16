import AVFoundation
import CoreMedia
import CoreGraphics
import Foundation

/// Post-processes a recording into an auto-zoomed version by punching in on the
/// click positions logged during capture — Cap's signature effect.
///
/// Motion comes from exponential smoothing of a target (scale, focus) signal,
/// baked into per-sample `setTransformRamp` segments so the zoom eases in and
/// out instead of snapping.
enum ZoomRenderer {

    enum RenderError: LocalizedError {
        case noVideoTrack
        case noKeyframes
        case exportFailed
        var errorDescription: String? {
            switch self {
            case .noVideoTrack: return "The recording has no video track."
            case .noKeyframes:  return "No click keyframes were found for this recording — nothing to zoom."
            case .exportFailed: return "The zoom export failed."
            }
        }
    }

    private static let sampleRate: Double = 30.0    // transform samples / sec
    /// AVFoundation layer-instruction transforms use a top-left origin here; flip
    /// if a render ever comes out vertically inverted.
    private static let flipY = false

    /// Tuning knobs, loaded from Preferences per render (UI-adjustable).
    struct Tuning {
        var scale: CGFloat
        var hold: Double
        var smoothing: CGFloat

        /// Clamp raw values into safe ranges: a scale <= 0 collapses the frame to
        /// a point, and smoothing outside (0, 1] freezes or oscillates the zoom.
        static func clamped(scale: Double, hold: Double, smoothing: Double) -> Tuning {
            Tuning(scale: max(1.0, CGFloat(scale)),
                   hold: max(0, hold),
                   smoothing: min(max(CGFloat(smoothing), 0.01), 1.0))
        }

        static func fromPreferences() -> Tuning {
            let p = Preferences.shared
            // Clamp: Preferences setters don't validate stored values.
            return clamped(scale: p.zoomScale, hold: p.zoomHold, smoothing: p.zoomSmoothing)
        }
    }

    static func render(recording url: URL,
                       tuning: Tuning = .fromPreferences(),
                       onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        let clicks = try loadKeyframes(for: url)
        guard !clicks.isEmpty else { throw RenderError.noKeyframes }

        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw RenderError.noVideoTrack
        }
        let size = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration)
        let totalSeconds = duration.seconds

        let samples = buildSamples(clicks: clicks, duration: totalSeconds, size: size,
                                   tuning: tuning)

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = size
        videoComposition.frameDuration = CMTime(value: 1, timescale: 60)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)

        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        for i in 0..<(samples.count - 1) {
            let a = samples[i], b = samples[i + 1]
            let range = CMTimeRange(
                start: CMTime(seconds: a.time, preferredTimescale: 600),
                end: CMTime(seconds: b.time, preferredTimescale: 600))
            layer.setTransformRamp(fromStart: a.transform, toEnd: b.transform, timeRange: range)
        }
        instruction.layerInstructions = [layer]
        videoComposition.instructions = [instruction]

        let outURL = url.deletingPathExtension()
            .deletingLastPathComponent()
            .appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-zoomed.mov")
        try? FileManager.default.removeItem(at: outURL)

        guard let export = AVAssetExportSession(
            asset: asset, presetName: AVAssetExportPresetHEVCHighestQuality) else {
            throw RenderError.exportFailed
        }
        export.videoComposition = videoComposition
        let progressTask = Task {
            for await state in export.states(updateInterval: 0.5) {
                if case .exporting(let progress) = state {
                    onProgress?(progress.fractionCompleted)
                }
            }
        }
        // Defensive no-op on the happy path (states() ends at a terminal state); only matters if export(to:as:) throws early.
        defer { progressTask.cancel() }
        try await export.export(to: outURL, as: .mov)

        return outURL
    }

    // MARK: - Motion timeline

    struct Sample { let time: Double; let transform: CGAffineTransform }

    static func buildSamples(clicks: [ClickLogger.Keyframe],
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

    static func target(at t: Double,
                       clicks: [ClickLogger.Keyframe],
                       tuning: Tuning) -> (CGFloat, CGPoint) {
        let active = clicks.lazy.filter { $0.isEnabled }

        // Manual hotkey zoom (sustained) wins: hold the zoom from a "zin" until
        // the matching "zout", regardless of the click hold window.
        // Note: a disabled zout with its zin still enabled extends the zoom to
        // the end of the clip (the editor always toggles pairs together; only
        // hand-edited sidecars can desync).
        var manual: ClickLogger.Keyframe?
        for k in active where (k.kind == "zin" || k.kind == "zout") && k.time <= t {
            manual = k
        }
        if let m = manual, m.kind == "zin" {
            return (CGFloat(m.scale ?? Double(tuning.scale)), CGPoint(x: m.x, y: m.y))
        }

        // Otherwise, transient auto-zoom: most recent click still inside its window.
        var activeClick: ClickLogger.Keyframe?
        for c in active where (c.kind == nil || c.kind == "click")
            && c.time <= t && t <= c.time + (c.hold ?? tuning.hold) {
            activeClick = c
        }
        if let c = activeClick {
            return (CGFloat(c.scale ?? Double(tuning.scale)), CGPoint(x: c.x, y: c.y))
        }
        return (1.0, CGPoint(x: 0.5, y: 0.5))
    }

    /// Zoom by `scale` about a normalized `focus` point: identity at scale 1,
    /// keeps the focus pixel fixed as it magnifies.
    private static func transform(scale: CGFloat,
                                  focus: CGPoint,
                                  size: CGSize) -> CGAffineTransform {
        let px = focus.x * size.width
        let pyTop = focus.y * size.height
        let py = flipY ? (size.height - pyTop) : pyTop
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: (1 - scale) * px, ty: (1 - scale) * py)
    }

    // MARK: - Sidecar

    private static func loadKeyframes(for url: URL) throws -> [ClickLogger.Keyframe] {
        let sidecar = url.deletingPathExtension().appendingPathExtension("zoom.json")
        guard let data = try? Data(contentsOf: sidecar) else { return [] }
        return (try? JSONDecoder().decode([ClickLogger.Keyframe].self, from: data)) ?? []
    }
}
