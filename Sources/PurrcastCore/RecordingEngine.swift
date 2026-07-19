import ScreenCaptureKit
import AVFoundation
import CoreMedia
import CoreGraphics
import AppKit

/// Captures the main display + system audio + microphone through ScreenCaptureKit
/// and muxes them into a QuickTime (.mov) file with AVAssetWriter.
///
/// Audio is written as two separate tracks (system + mic) on purpose — that keeps
/// the door open for independent level control in the zoom/edit pass later, the
/// same way Cap keeps its tracks separate.
/// What to capture. `.region` is expressed in GLOBAL AppKit points (primary
/// screen's bottom-left origin — the rect may live on any display, including
/// negative coordinates); `.window` carries a filter chosen via the system
/// picker. `.fullScreen` records the display containing `anchor` (a global
/// AppKit point captured at trigger time, so the target can't drift while the
/// countdown runs); nil anchor = the primary display (deterministic for e2e).
enum CaptureTarget {
    case fullScreen(anchor: CGPoint?)
    case region(CGRect)
    case window(SCContentFilter)
}

private extension NSScreen {
    var displayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class RecordingEngine: NSObject, SCStreamOutput, SCStreamDelegate {

    enum EngineError: LocalizedError {
        case noDisplay, writerInit, screenPermissionDenied

        var errorDescription: String? {
            switch self {
            case .noDisplay:
                return "No display was found to capture."
            case .writerInit:
                return "Could not set up the video writer."
            case .screenPermissionDenied:
                return """
                Screen Recording permission is required.

                Enable Purrcast in:
                System Settings ▸ Privacy & Security ▸ Screen Recording

                Then quit and relaunch Purrcast.
                """
            }
        }
    }

    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var systemAudioInput: AVAssetWriterInput?
    private var micInput: AVAssetWriterInput?

    private let sampleQueue = DispatchQueue(label: "nono.today.purrcast.samples")
    private var sessionStarted = false
    private var loggedFailure = false
    private var zoomHotKey: HotKey?

    private(set) var isRecording = false
    private(set) var outputURL: URL?

    /// Wall-clock time recording started — drives the status-bar elapsed timer.
    private(set) var recordingStartDate: Date?

    /// Timeline of click positions (seconds from recording start + normalized point)
    /// used later to drive automatic zoom.
    private let clickLogger = ClickLogger()
    /// Live "keyframe logged" feedback — excluded from the capture filter so
    /// the user sees it but the recording doesn't.
    private let feedback = ZoomFeedbackOverlay()
    private var recordingStart: CMTime = .zero

    /// Called on the main queue whenever recording starts/stops.
    var onStateChange: ((Bool) -> Void)?

    // MARK: - Lifecycle

    func start(target: CaptureTarget = .fullScreen(anchor: nil)) async throws {
        guard !isRecording else { return }

        // Trigger / verify the Screen Recording TCC prompt up front so a denial
        // surfaces as a clear message instead of an SCStream error mid-setup.
        let pre = CGPreflightScreenCaptureAccess()
        NSLog("[Purrcast] CGPreflightScreenCaptureAccess = \(pre)")
        if !pre {
            let granted = CGRequestScreenCaptureAccess()
            NSLog("[Purrcast] CGRequestScreenCaptureAccess = \(granted)")
            if !granted { throw EngineError.screenPermissionDenied }
        }

        // resolve() shows the feedback overlay; anything failing between here
        // and a running stream must tear it down again.
        let (filter, pixelWidth, pixelHeight, sourceRect, captureSpace): (SCContentFilter, Int, Int, CGRect?, CaptureSpace?)
        do {
            (filter, pixelWidth, pixelHeight, sourceRect, captureSpace) = try await resolve(target)
        } catch {
            await MainActor.run { self.feedback.hide() }
            throw error
        }

        let config = SCStreamConfiguration()
        config.width = pixelWidth
        config.height = pixelHeight
        if let sourceRect { config.sourceRect = sourceRect }
        config.showsCursor = true
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let prefs = Preferences.shared
        let wantsSystemAudio = prefs.captureSystemAudio
        let wantsMicrophone = prefs.captureMicrophone
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(prefs.fps))
        config.queueDepth = 6

        // System audio (macOS 13+)
        config.capturesAudio = wantsSystemAudio
        config.sampleRate = 48_000
        config.channelCount = 2

        // Microphone (macOS 15+) — no BlackHole needed.
        config.captureMicrophone = wantsMicrophone
        // config.microphoneCaptureDeviceID = nil  // default input device

        let url = Self.makeOutputURL()
        do {
            try configureWriter(url: url, width: pixelWidth, height: pixelHeight,
                                includeSystemAudio: wantsSystemAudio,
                                includeMicrophone: wantsMicrophone)
        } catch {
            await MainActor.run { self.feedback.hide() }
            throw error
        }
        outputURL = url
        loggedFailure = false
        debugLog("start: \(pixelWidth)x\(pixelHeight) -> \(url.lastPathComponent)")

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        if wantsSystemAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        }
        if wantsMicrophone {
            try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: sampleQueue)
        }
        self.stream = stream

        do {
            try await stream.startCapture()
        } catch {
            await MainActor.run { self.feedback.hide() }
            throw error
        }

        clickLogger.start(space: captureSpace)
        await MainActor.run {
            let overlay = self.feedback
            self.clickLogger.onKeyframe = { point, kind in
                MainActor.assumeIsolated {
                    switch kind {
                    case "zin": overlay.setBadge(scale: Preferences.shared.zoomScale)
                    case "zout": overlay.setBadge(scale: nil)
                    default: overlay.ripple(at: point)
                    }
                }
            }
        }

        // Manual-zoom hotkey during recording (default ⌃⌥Z, user-configurable).
        // Note: stays registered while recording — capturing a new shortcut in
        // Settings mid-recording will trigger it instead of recording the key.
        let zoomCombo = prefs.manualZoomHotKey
        zoomHotKey = HotKey(keyCode: zoomCombo.keyCode,
                            modifiers: zoomCombo.carbonModifiers) { [weak self] in
            self?.clickLogger.toggleManualZoom()
        }
        debugLog("zoom hotkey (\(zoomCombo.display)) registered: \(zoomHotKey != nil)")

        isRecording = true
        recordingStartDate = Date()
        await MainActor.run { self.onStateChange?(true) }
    }

    /// Resolve a target into (filter, pixelWidth, pixelHeight, sourceRect?,
    /// captureSpace?). HEVC needs even dimensions, so sizes round down to even.
    private func resolve(_ target: CaptureTarget) async throws
        -> (SCContentFilter, Int, Int, CGRect?, CaptureSpace?) {

        switch target {
        case .window(let filter):
            let scale = filter.pointPixelScale > 0 ? CGFloat(filter.pointPixelScale) : 2.0
            let w = evenDown(filter.contentRect.width * scale)
            let h = evenDown(filter.contentRect.height * scale)
            // Click keyframes normalize over the window's frame AT START; a
            // window moved mid-recording drifts, but that still beats the old
            // cursor-screen normalization, which was wrong for every click.
            let primaryHeight = await MainActor.run { NSScreen.screens.first?.frame.height ?? 0 }
            let area = RegionMath.appKitRect(fromCG: filter.contentRect,
                                             primaryHeight: primaryHeight)
            // A window filter only captures the picked window, so the feedback
            // overlay is invisible to the recording without any exclusion.
            let onScreen = await MainActor.run { () -> Bool in
                guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(area) })
                else { return false }
                feedback.show(screenFrame: screen.frame, area: area)
                return true
            }
            debugLog("resolve window: \(filter.contentRect) scale=\(scale) area=\(area) -> \(w)x\(h)")
            return (filter, w, h, nil, onScreen ? CaptureSpace(area: area) : nil)

        case .region(let rect):
            let screens = await screensSnapshot()
            // Display bounds via CoreGraphics (not SCK) so the overlay can be
            // shown BEFORE SCShareableContent enumerates windows — it must be
            // on screen at fetch time to be excludable from the filter.
            let displayInfos = screens.map {
                RegionMath.Display(id: $0.id, frame: CGDisplayBounds(CGDirectDisplayID($0.id)))
            }
            guard let resolved = RegionMath.resolve(rect: rect, screens: screens,
                                                    displays: displayInfos,
                                                    primaryHeight: screens.first?.frame.height ?? 0),
                  let screenFrame = screens.first(where: { $0.id == resolved.displayID })?.frame
            else { throw EngineError.noDisplay }
            let overlayNumber = await MainActor.run { () -> Int? in
                feedback.show(screenFrame: screenFrame, area: resolved.clipped)
                return feedback.windowNumber
            }
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false)
            guard let display = content.displays.first(where: {
                UInt32($0.displayID) == resolved.displayID
            }) else { throw EngineError.noDisplay }
            let filter = SCContentFilter(display: display,
                                         excludingWindows: overlayWindows(in: content, number: overlayNumber))
            let w = evenDown(resolved.sourceRect.width * resolved.scale)
            let h = evenDown(resolved.sourceRect.height * resolved.scale)
            debugLog("resolve region: appkit=\(rect) display=\(resolved.displayID) sourceRect=\(resolved.sourceRect) scale=\(resolved.scale) -> \(w)x\(h)")
            return (filter, w, h, resolved.sourceRect,
                    CaptureSpace(area: resolved.clipped))

        case .fullScreen(let anchor):
            let screens = await screensSnapshot()
            // The display containing the trigger-time anchor — "the screen I
            // was on when I hit record" — not whichever SCK lists first.
            guard let screen = anchor.flatMap({ pt in
                screens.first { NSMouseInRect(pt, $0.frame, false) }
            }) ?? screens.first else { throw EngineError.noDisplay }
            let overlayNumber = await MainActor.run { () -> Int? in
                feedback.show(screenFrame: screen.frame, area: screen.frame)
                return feedback.windowNumber
            }
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false)
            guard let display = content.displays.first(where: {
                UInt32($0.displayID) == screen.id
            }) ?? content.displays.first else { throw EngineError.noDisplay }
            let filter = SCContentFilter(display: display,
                                         excludingWindows: overlayWindows(in: content, number: overlayNumber))
            let scale = screen.scale
            let w = evenDown(CGFloat(display.width) * scale)
            let h = evenDown(CGFloat(display.height) * scale)
            debugLog("resolve fullScreen: display=\(display.displayID) scale=\(scale) -> \(w)x\(h)")
            return (filter, w, h, nil, CaptureSpace(area: screen.frame))
        }
    }

    /// The feedback overlay's SCWindow (as a list for the filter API); empty
    /// when the overlay is hidden or SCK didn't see it — capture then simply
    /// includes the ripples instead of failing.
    private func overlayWindows(in content: SCShareableContent, number: Int?) -> [SCWindow] {
        guard let number else { return [] }
        return content.windows.filter { $0.windowID == UInt32(number) }
    }

    private func screensSnapshot() async -> [RegionMath.Screen] {
        await MainActor.run {
            NSScreen.screens.map {
                RegionMath.Screen(id: $0.displayID, frame: $0.frame,
                                  scale: $0.backingScaleFactor)
            }
        }
    }

    private func evenDown(_ value: CGFloat) -> Int {
        let v = Int(value.rounded(.down))
        return max(2, v - (v % 2))
    }

    func stop() async {
        guard isRecording else { return }
        isRecording = false
        recordingStartDate = nil
        zoomHotKey = nil   // unregister the manual-zoom hotkey
        await MainActor.run {
            self.feedback.hide()
            self.clickLogger.onKeyframe = nil
        }

        try? await stream?.stopCapture()
        stream = nil

        // Drain the writer on the sample queue so no append races the finish.
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            sampleQueue.async {
                self.videoInput?.markAsFinished()
                self.systemAudioInput?.markAsFinished()
                self.micInput?.markAsFinished()
                cont.resume()
            }
        }
        debugLog("stop: pre-finish status=\(writer?.status.rawValue ?? -1) err=\(String(describing: writer?.error))")
        await writer?.finishWriting()
        debugLog("stop: post-finish status=\(writer?.status.rawValue ?? -1) err=\(String(describing: writer?.error)) file=\(outputURL?.lastPathComponent ?? "nil")")

        // Persist zoom keyframes next to the recording.
        if let url = outputURL {
            clickLogger.stop()
            clickLogger.write(besideRecording: url, recordingStart: recordingStart)
        }

        await MainActor.run { self.onStateChange?(false) }
    }

    // MARK: - Writer setup

    private func configureWriter(url: URL, width: Int, height: Int,
                                 includeSystemAudio: Bool, includeMicrophone: Bool) throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(videoInput) else { throw EngineError.writerInit }
        writer.add(videoInput)

        // Only add audio inputs that will actually receive samples — an unfed
        // input risks a bad finishWriting() (moov-less file).
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 160_000
        ]
        var systemAudioInput: AVAssetWriterInput?
        if includeSystemAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            systemAudioInput = input
        }

        var micInput: AVAssetWriterInput?
        if includeMicrophone {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            micInput = input
        }

        self.writer = writer
        self.videoInput = videoInput
        self.systemAudioInput = systemAudioInput
        self.micInput = micInput
        self.sessionStarted = false
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream,
                didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer), let writer else { return }

        switch type {
        case .screen:
            guard isFrameComplete(sampleBuffer) else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            if !sessionStarted {
                guard writer.status == .unknown else { return }
                writer.startWriting()
                writer.startSession(atSourceTime: pts)
                recordingStart = pts
                clickLogger.markStart(pts)
                sessionStarted = true
            }
            if videoInput?.isReadyForMoreMediaData == true {
                appendChecked(videoInput, sampleBuffer, "video")
            }

        case .audio:
            guard sessionStarted, systemAudioInput?.isReadyForMoreMediaData == true else { return }
            appendChecked(systemAudioInput, sampleBuffer, "audio")

        case .microphone:
            guard sessionStarted, micInput?.isReadyForMoreMediaData == true else { return }
            appendChecked(micInput, sampleBuffer, "mic")

        @unknown default:
            break
        }
    }

    /// Append and surface the first failure — a failed append poisons the whole
    /// writer (status → .failed) and finishWriting() then produces a moov-less,
    /// unplayable file. We log it so we can see exactly which track/PTS broke.
    private func appendChecked(_ input: AVAssetWriterInput?, _ sb: CMSampleBuffer, _ label: String) {
        guard let input, writer?.status == .writing else {
            if writer?.status == .failed, !loggedFailure {
                loggedFailure = true
                debugLog("writer FAILED before \(label) append: \(String(describing: writer?.error))")
            }
            return
        }
        if !input.append(sb), !loggedFailure {
            loggedFailure = true
            let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
            debugLog("\(label) append FAILED @\(pts)s status=\(writer?.status.rawValue ?? -1) err=\(String(describing: writer?.error))")
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        debugLog("stream didStopWithError: \(error)")
        // The stream ended on its own (display change, permission revoked, etc.).
        // Finalize so we don't leave a corrupt file.
        Task { await self.stop() }
    }

    // MARK: - Helpers

    /// Append-only debug log next to the recordings (unified logging is unreliable
    /// for this app on this machine).
    private func debugLog(_ msg: String) {
        let line = "\(Date()) \(msg)\n"
        let dir = Preferences.shared.resolvedSaveDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let logURL = dir.appendingPathComponent("purrcast-debug.log")
        guard let data = line.data(using: .utf8) else { return }
        if let fh = try? FileHandle(forWritingTo: logURL) {
            fh.seekToEndOfFile(); fh.write(data); try? fh.close()
        } else {
            try? data.write(to: logURL)
        }
    }

    private func isFrameComplete(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(
            sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let attachments = attachmentsArray.first,
              let rawStatus = attachments[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus) else {
            return false
        }
        return status == .complete
    }

    static func makeOutputURL() -> URL {
        let folder = Preferences.shared.resolvedSaveDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Self.timestamp()
        return folder.appendingPathComponent("Recording-\(stamp).mov")
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return f.string(from: Date())
    }
}
