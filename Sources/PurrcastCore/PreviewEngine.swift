import SwiftUI
import AVFoundation
import AppKit

/// Owns the preview AVPlayer and the live zoom state: a 30Hz observer computes
/// the renderer's target for the current time, eases toward it with the same
/// exponential smoothing, and hands the resulting transform to the hosting view.
@MainActor
final class PreviewEngine: ObservableObject {
    let player: AVPlayer
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var zoomLevel: CGFloat = 1.0

    private weak var model: ZoomEditorModel?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var curScale: CGFloat = 1
    private var curFocus = CGPoint(x: 0.5, y: 0.5)
    /// Set by the hosting view; called with each transform to apply.
    var applyTransform: ((CGAffineTransform) -> Void)?
    /// Set by the hosting view; the aspect-fit video layer's current size.
    var layerSize: CGSize = .zero

    init(model: ZoomEditorModel) {
        self.model = model
        self.player = AVPlayer(url: model.recording)
        player.actionAtItemEnd = .pause
        let interval = CMTime(value: 1, timescale: 30)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        // actionAtItemEnd = .pause stops the player without touching our flag;
        // sync isPlaying (and re-enable refreshPaused) at natural end-of-clip.
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isPlaying = false
                self.snap(at: self.currentTime)
            }
        }
    }

    func shutdown() {
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        isPlaying = false
    }

    func togglePlay() {
        if isPlaying { player.pause() } else {
            // Replay from the top when at the end.
            if let d = player.currentItem?.duration.seconds, d.isFinite,
               player.currentTime().seconds >= d - 0.05 {
                player.seek(to: .zero)
            }
            player.play()
        }
        isPlaying.toggle()
    }

    func seek(to seconds: Double) {
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        snap(at: seconds)
    }

    /// Recompute the paused frame immediately — called when segment edits
    /// change the zoom parameters while not playing.
    func refreshPaused() {
        guard !isPlaying else { return }
        snap(at: currentTime)
    }

    /// Playback tick: ease toward the target like the renderer does per sample.
    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        currentTime = seconds
        guard let model else { return }
        let tuning = ZoomRenderer.Tuning.fromPreferences()
        let (ts, tf) = ZoomRenderer.target(at: seconds, clicks: model.effectiveKeyframes,
                                           tuning: tuning)
        curScale = StudioPreviewMath.smoothStep(current: curScale, target: ts,
                                                smoothing: tuning.smoothing)
        curFocus.x = StudioPreviewMath.smoothStep(current: curFocus.x, target: tf.x,
                                                  smoothing: tuning.smoothing)
        curFocus.y = StudioPreviewMath.smoothStep(current: curFocus.y, target: tf.y,
                                                  smoothing: tuning.smoothing)
        push()
    }

    /// Seek/pause path: no easing lag — land exactly on the target state.
    private func snap(at seconds: Double) {
        currentTime = seconds
        guard let model else { return }
        let tuning = ZoomRenderer.Tuning.fromPreferences()
        let (ts, tf) = ZoomRenderer.target(at: seconds, clicks: model.effectiveKeyframes,
                                           tuning: tuning)
        curScale = ts
        curFocus = tf
        push()
    }

    private func push() {
        zoomLevel = curScale
        guard layerSize != .zero else { return }
        applyTransform?(StudioPreviewMath.zoomTransform(scale: curScale, focus: curFocus,
                                                        layerSize: layerSize))
    }
}

/// Hosts the AVPlayerLayer, keeps it aspect-fit on resize, and applies the
/// engine's zoom transforms without implicit animation.
struct PlayerPreviewView: NSViewRepresentable {
    let engine: PreviewEngine

    func makeNSView(context: Context) -> PreviewContainerView {
        PreviewContainerView(engine: engine)
    }

    func updateNSView(_ nsView: PreviewContainerView, context: Context) {}

    final class PreviewContainerView: NSView {
        private let playerLayer: AVPlayerLayer
        /// Clips the zoomed video to the aspect-fit rect so it can't bleed
        /// into the letterbox bars (the container clips only at its own edge).
        private let clipLayer = CALayer()
        private let engine: PreviewEngine
        private var readyObservation: NSKeyValueObservation?

        init(engine: PreviewEngine) {
            self.engine = engine
            self.playerLayer = AVPlayerLayer(player: engine.player)
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
            layer?.masksToBounds = true
            playerLayer.videoGravity = .resize   // our frame IS the aspect-fit rect
            playerLayer.anchorPoint = .zero
            clipLayer.masksToBounds = true
            clipLayer.anchorPoint = .zero
            clipLayer.addSublayer(playerLayer)
            layer?.addSublayer(clipLayer)
            engine.applyTransform = { [weak self] transform in
                guard let self else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.playerLayer.setAffineTransform(transform)
                CATransaction.commit()
            }
            // presentationSize is .zero until the item is ready, so layout()
            // falls back to 16:9 — relayout once real dimensions arrive.
            readyObservation = playerLayer.observe(\.isReadyForDisplay,
                                                   options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.needsLayout = true }
            }
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            let videoSize = engine.player.currentItem?.presentationSize ?? .zero
            let fallback = videoSize == .zero ? CGSize(width: 16, height: 9) : videoSize
            let fit = StudioPreviewMath.aspectFitRect(video: fallback, in: bounds.size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            clipLayer.frame = fit
            playerLayer.setAffineTransform(.identity)
            playerLayer.frame = CGRect(origin: .zero, size: fit.size)
            CATransaction.commit()
            engine.layerSize = fit.size
            engine.refreshPaused()
        }
    }
}
