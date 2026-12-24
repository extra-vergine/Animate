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
    /// True from Cancel until the export has ended and its unfinished movie is deleted.
    @Published private(set) var isStoppingExport = false
    @Published private(set) var lastExport: URL?
    @Published var errorMessage: String?

    private var model: Entity?
    private var previewRenderer: FrameRenderer?
    private var isRenderingPreview = false
    private var previewPending = false
    private var exporter: VideoExporter?
    private var exportTask: Task<Void, Never>?
    private var playTask: Task<Void, Never>?

    static let previewSize = (width: 1280, height: 720)

    /// All export settings are remembered between launches, as JSON under `settings`. The other
    /// keys are from versions that remembered only the metadata choices.
    private enum Keys {
        static let settings = "exportSettings"
        static let showLogo = "showLogo", logoPath = "logoPath"
        static let showCopyright = "showCopyright", copyrightText = "copyrightText"
    }

    init() {
        settings = Self.savedSettings()
    }

    private static func savedSettings() -> ExportSettings {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Keys.settings),
           var s = try? JSONDecoder().decode(ExportSettings.self, from: data) {
            s.musicURL = s.musicURL.flatMap(MusicLibrary.findAgain)
            if s.copyrightText.isEmpty { s.copyrightText = Company.copyright }
            return s
        }
        var s = ExportSettings()
        s.showLogo = defaults.bool(forKey: Keys.showLogo)
        if let path = defaults.string(forKey: Keys.logoPath), !path.isEmpty {
            s.logoURL = URL(fileURLWithPath: path)
        }
        s.showCopyright = defaults.bool(forKey: Keys.showCopyright)
        s.copyrightText = defaults.string(forKey: Keys.copyrightText) ?? Company.copyright
        return s
    }

    private func saveSettings() {
        var s = settings
        // The app's own copyright line is saved as empty, so it follows the app when the year changes.
        if s.copyrightText == Company.copyright { s.copyrightText = "" }
        guard let data = try? JSONEncoder().encode(s) else { return }
        UserDefaults.standard.set(data, forKey: Keys.settings)
    }

    func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .pdf, .svg, .tiff, .jpeg, .heic]
        panel.message = "Choose a logo. A PNG with transparency, a PDF or an SVG works best."
        if panel.runModal() == .OK, let url = panel.url {
            settings.logoURL = url
            settings.showLogo = true
        }
    }

    var hasModel: Bool { model != nil }
    var isExporting: Bool { exportProgress != nil }
    /// True while an export runs that nobody has stopped yet; closing the window or quitting asks first.
    var exportNeedsConfirmation: Bool { isExporting && !isStoppingExport }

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
        if old != settings { saveSettings() }
        if old.zUp != settings.zUp, let url = sourceURL {
            open(url)
        } else if old != settings {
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
        let container = settings.effectiveContainer
        panel.allowedContentTypes = [container == .mov ? .quickTimeMovie : .mpeg4Movie]
        let name = sourceURL?.deletingPathExtension().lastPathComponent ?? "Animation"
        panel.nameFieldStringValue = "\(name) \(settings.motionPath.title).\(container.fileExtension)"
        guard panel.runModal() == .OK, var url = panel.url else { return }
        // The switch decides the container, so the file name always gets the matching ending.
        if url.pathExtension.lowercased() != container.fileExtension {
            url = url.deletingPathExtension().appendingPathExtension(container.fileExtension)
        }

        let exporter = VideoExporter()
        self.exporter = exporter
        exportProgress = 0
        lastExport = nil
        let settings = settings
        exportTask = Task {
            defer {
                exportProgress = nil
                isStoppingExport = false
                exportTask = nil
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
        guard let exporter else { return }
        isStoppingExport = true
        exporter.cancel()
    }

    /// Returns once no export is running any more, including the cleanup of its unfinished movie.
    func waitForExportToEnd() async {
        await exportTask?.value
    }
}
