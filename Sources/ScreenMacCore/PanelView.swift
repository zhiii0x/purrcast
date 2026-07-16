import SwiftUI
import AVFoundation
import AppKit

/// Closures the panel invokes — provided by MenuBarController so the view stays
/// decoupled from the recording machinery.
struct PanelActions {
    var recordFullScreen: () -> Void
    var recordWindow: () -> Void
    var recordRegion: () -> Void
    var openZoomEditor: (URL) -> Void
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

    /// Invalidates in-flight refresh loads so an older slow load can't clobber a newer one.
    private var refreshGeneration = 0

    /// Reload metadata + thumbnail for the given recording (nil hides the section).
    func refresh(url: URL?) {
        refreshGeneration += 1
        let generation = refreshGeneration
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            recent = nil
            return
        }
        // A new recording never had a zoom attempt; same-url refresh keeps
        // in-flight progress visible.
        if url != recent?.url { zoomState = .idle }
        Task {
            let asset = AVURLAsset(url: url)
            let rawDuration = (try? await asset.load(.duration).seconds) ?? 0
            // .indefinite durations come back as NaN — never let that reach the UI.
            let duration = rawDuration.isFinite ? rawDuration : 0
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 135)
            let time = CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)
            let cg = try? await gen.image(at: time).image
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = attrs?[.modificationDate] as? Date ?? Date()
            guard generation == self.refreshGeneration else { return }
            self.recent = Recent(url: url, modified: modified, duration: duration,
                                 thumbnail: cg.map { NSImage(cgImage: $0, size: .zero) })
        }
    }

    func applyZoom() {
        guard let recent else { return }
        if case .rendering = zoomState { return }   // already rendering
        // An in-flight render for an old recording must not overwrite the new
        // recording's row — every zoomState write checks the row still shows renderURL.
        let renderURL = recent.url
        zoomState = .rendering(0)
        Task {
            do {
                let out = try await ZoomRenderer.render(recording: renderURL) { fraction in
                    Task { @MainActor in
                        // Also require .rendering: a late tick must not resurrect
                        // stale progress over .idle/.failed (soft-locks Apply Zoom).
                        if self.recent?.url == renderURL, case .rendering = self.zoomState {
                            self.zoomState = .rendering(fraction)
                        }
                    }
                }
                if self.recent?.url == renderURL { self.zoomState = .idle }
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } catch {
                if self.recent?.url == renderURL {
                    self.zoomState = .failed(error.localizedDescription)
                }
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
                chip(L10n.t(.editZoom), prominent: false) {
                    if let recent = model.recent { actions.openZoomEditor(recent.url) }
                }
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
        guard seconds.isFinite else { return "0:00" }   // Int(NaN/inf) traps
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
