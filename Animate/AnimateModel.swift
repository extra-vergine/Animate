import AnimateKit
import AppKit
import RealityKit
import SwiftUI
import UniformTypeIdentifiers

/// The app's state: the dropped model, the export settings, the preview and the export.
@MainActor
final class AnimateModel: ObservableObject {
    static let shared = AnimateModel()

    @Published var settings = ExportSettings() {
        didSet { settingsChanged(from: oldValue) }
    }
    @Published private(set) var sourceURL: URL?
    @Published private(set) var isLoading = false
    @Published private(set) var preview: CGImage?
    /// Normalized time shown in the preview, 0...1.
    @Published var previewTime: Double = 0.1 {
        didSet { if !isPlaying { refreshPreview() } }
    }
    @Published private(set) var isPlaying = false
    @Published private(set) var exportProgress: Double?
    @Published private(set) var lastExport: URL?
    @Published var errorMessage: String?

    private var model: Entity?
    private var previewRenderer: FrameRenderer?
    private var isRenderingPreview = false
    private var previewPending = false
    private var exporter: VideoExporter?
    private var playTask: Task<Void, Never>?

    static let previewSize = (width: 1280, height: 720)

    var hasModel: Bool { model != nil }
    var isExporting: Bool { exportProgress != nil }

    // MARK: Opening

    func open(_ url: URL) {
        Task { await load(url) }
    }

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.usd, .usdz]
        panel.allowsOtherFileTypes = true
        panel.message = "Choose a USD file to animate."
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    private func load(_ url: URL) async {
        stopPlaying()
        isLoading = true
        defer { isLoading = false }
        do {
            let entity = try await ModelLoader.load(url, zUp: settings.zUp)
            model = entity
            sourceURL = url
            previewRenderer = try FrameRenderer(model: entity, width: Self.previewSize.width,
                                                height: Self.previewSize.height, settings: settings)
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            refreshPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func settingsChanged(from old: ExportSettings) {
        if old.zUp != settings.zUp, let url = sourceURL {
            open(url)
        } else if old.motionPath != settings.motionPath || old.background != settings.background || old.loop != settings.loop {
            previewRenderer?.apply(settings)
            refreshPreview()
        }
    }

    // MARK: Preview

    func refreshPreview() {
        guard let renderer = previewRenderer else { return }
        if isRenderingPreview { previewPending = true; return }
        isRenderingPreview = true
        Task {
            defer { isRenderingPreview = false }
            repeat {
                previewPending = false
                do {
                    preview = try await renderer.image(t: settings.pathTime(atClipFraction: previewTime))
                } catch {
                    errorMessage = error.localizedDescription
                    previewPending = false
                }
            } while previewPending
        }
    }

    /// Plays the preview in real time, as fast as the preview renders (about 15 fps or better).
    func togglePlaying() {
        if isPlaying { stopPlaying(); return }
        guard let renderer = previewRenderer else { return }
        isPlaying = true
        playTask = Task {
            var last = Date()
            while !Task.isCancelled {
                let now = Date()
                var t = previewTime + now.timeIntervalSince(last) / settings.duration
                last = now
                if t > 1 { t -= 1 }
                previewTime = t
                if let image = try? await renderer.image(t: settings.pathTime(atClipFraction: t)) { preview = image }
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
    }

    func stopPlaying() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    // MARK: Export

    func export() {
        guard let model, !isExporting else { return }
        stopPlaying()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.quickTimeMovie, .mpeg4Movie]
        let name = sourceURL?.deletingPathExtension().lastPathComponent ?? "Animation"
        panel.nameFieldStringValue = "\(name) \(settings.motionPath.title).mov"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let exporter = VideoExporter()
        self.exporter = exporter
        exportProgress = 0
        lastExport = nil
        let settings = settings
        Task {
            defer {
                exportProgress = nil
                self.exporter = nil
            }
            do {
                try await exporter.export(model: model, settings: settings, to: url) { progress in
                    self.exportProgress = progress
                }
                lastExport = url
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch is CancellationError {
                // Cancelled by the user: nothing to report.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func cancelExport() {
        exporter?.cancel()
    }
}
