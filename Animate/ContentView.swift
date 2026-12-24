import AnimateKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: AnimateModel
    @State private var isTargeted = false

    var body: some View {
        Group {
            if model.hasModel {
                HSplitView {
                    PreviewPane()
                        .frame(minWidth: 560)
                    SettingsPane()
                        .frame(minWidth: 320, idealWidth: 340, maxWidth: 420)
                }
            } else {
                DropZone(isTargeted: isTargeted)
            }
        }
        .overlay {
            if model.isLoading {
                ProgressView("Loading…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: ModelLoader.canOpen) else { return false }
            model.open(url)
            return true
        } isTargeted: { isTargeted = $0 }
        .alert("Animate", isPresented: Binding(get: { model.errorMessage != nil },
                                               set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        // Shown on closing the window and on quitting. AppDelegate then waits for the export to clean up.
        .dismissalConfirmationDialog("Stop the export?", shouldPresent: model.exportNeedsConfirmation) {
            Button("Stop Export", role: .destructive) { model.cancelExport() }
            Button("Keep Exporting", role: .cancel) {}
        } message: {
            Text("If you close Animate now, the export stops and the unfinished movie is deleted.")
        }
        .navigationTitle(model.sourceURL?.lastPathComponent ?? "Animate")
    }
}

/// The empty window: drop a USD file here or open one.
struct DropZone: View {
    @EnvironmentObject private var model: AnimateModel
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 56, weight: .thin))
                .foregroundStyle(.secondary)
            Text("Drop a USD file here")
                .font(.title2)
            Text(".usdz, .usd, .usda or .usdc, for example a board exported from Inspector")
                .foregroundStyle(.secondary)
            Button("Open…") { model.showOpenPanel() }
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
                .padding(24)
        }
    }
}

/// The rendered preview with a scrubber. It uses the same renderer as the export.
struct PreviewPane: View {
    @EnvironmentObject private var model: AnimateModel

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                if model.settings.isTransparent {
                    Checkerboard()
                        .aspectRatio(16 / 9, contentMode: .fit)
                }
                if let image = model.preview {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Button {
                    model.togglePlaying()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 16)
                }
                .help(model.isPlaying ? "Pause" : "Play the preview")
                Slider(value: $model.previewTime, in: 0...1)
                Text(timeLabel)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
            }
        }
        .padding(16)
    }

    private var timeLabel: String {
        let seconds = model.previewTime * model.settings.duration
        return String(format: "%.1f / %.0f s", seconds, model.settings.duration)
    }
}

/// Duration, motion path, music and output format, and the Export button.
struct SettingsPane: View {
    @EnvironmentObject private var model: AnimateModel
    @AppStorage(MusicLibrary.folderKey) private var musicFolder = ""

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Animation") {
                    LabeledContent("Duration") {
                        HStack {
                            Slider(value: $model.settings.duration, in: ExportSettings.durationRange, step: 1)
                            Text("\(Int(model.settings.duration)) s")
                                .monospacedDigit()
                                .frame(width: 36, alignment: .trailing)
                        }
                    }
                    Picker("Motion path", selection: $model.settings.motionPath) {
                        ForEach(MotionPathKind.allCases) { Text($0.title).tag($0) }
                    }
                    Text(model.settings.motionPath.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Toggle("Loop", isOn: $model.settings.loop)
                    Text(loopNote)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("Music") {
                    Picker("Track", selection: $model.settings.musicURL) {
                        Text("None").tag(URL?.none)
                        let builtIn = MusicLibrary.builtInTracks()
                        if !builtIn.isEmpty {
                            Section("Built-in") {
                                ForEach(builtIn) { Text($0.title).tag(URL?.some($0.url)) }
                            }
                        }
                        let folder = MusicLibrary.folderTracks()
                        if !folder.isEmpty {
                            Section("Music folder") {
                                ForEach(folder) { Text($0.title).tag(URL?.some($0.url)) }
                            }
                        }
                        if let url = model.settings.musicURL,
                           !(builtIn + folder).contains(where: { $0.url == url }) {
                            Divider()
                            Text(url.deletingPathExtension().lastPathComponent).tag(URL?.some(url))
                        }
                    }
                    Button("Choose Track…") { chooseTrack() }
                    if musicFolder.isEmpty {
                        Text("Pick a music folder in Settings to list its tracks here.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Metadata") {
                    Toggle("Logo", isOn: $model.settings.showLogo)
                    if model.settings.showLogo {
                        LabeledContent("Logo file") {
                            HStack {
                                Text(model.settings.logoURL?.lastPathComponent ?? "None")
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .foregroundStyle(.secondary)
                                Button("Choose…") { model.chooseLogo() }
                            }
                        }
                    }
                    Toggle("Copyright", isOn: $model.settings.showCopyright)
                    if model.settings.showCopyright {
                        TextField("Copyright text", text: $model.settings.copyrightText)
                    }
                    Text("The logo sits in the lower right corner and the copyright in the lower left. The copyright is also written into the movie's file info.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("Output") {
                    Picker("Format", selection: $model.settings.format) {
                        ForEach(OutputFormat.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Frame rate", selection: $model.settings.frameRate) {
                        ForEach(ExportSettings.frameRates, id: \.self) { Text("\($0) fps").tag($0) }
                    }
                    Picker("Container", selection: $model.settings.container) {
                        ForEach(Container.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(model.settings.isTransparent)
                    Toggle("Transparent background", isOn: $model.settings.transparentBackground)
                        .disabled(!model.settings.canBeTransparent)
                    if !model.settings.isTransparent {
                        ColorPicker("Background", selection: backgroundColor, supportsOpacity: false)
                    }
                    Text(outputNote)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Toggle("File is Z-up (turn upright)", isOn: $model.settings.zUp)
                }
            }
            .formStyle(.grouped)
            Divider()
            ExportBar()
                .padding(16)
        }
    }

    private var outputNote: String {
        let s = model.settings
        if s.isTransparent {
            return "HEVC with transparency is saved as a .mov, the only container that keeps the transparency. Final Cut Pro, Motion and Keynote read it directly."
        }
        if s.transparentBackground && !s.canBeTransparent {
            return "H.264 has no transparency. Pick an HEVC (H.265) format for a transparent background."
        }
        return s.container == .mp4
            ? ".mp4 plays everywhere: web pages, Windows, Android and social media."
            : ".mov is Apple's QuickTime format, best for Final Cut Pro and Keynote."
    }

    private var loopNote: String {
        let s = model.settings
        if !s.loop { return "Plays the path once, from start to end." }
        return s.motionPath.isCyclic
            ? "Ends where it starts, so the movie repeats seamlessly."
            : "Plays the path forward and back, so the movie repeats seamlessly."
    }

    private var backgroundColor: Binding<Color> {
        Binding {
            let c = model.settings.background
            return Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
        } set: { color in
            guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
            model.settings.background = RGBColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
        }
    }

    private func chooseTrack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK, let url = panel.url {
            model.settings.musicURL = url
        }
    }
}

struct ExportBar: View {
    @EnvironmentObject private var model: AnimateModel

    var body: some View {
        if let progress = model.exportProgress {
            HStack {
                ProgressView(value: progress) {
                    Text("Exporting frame \(Int(progress * Double(model.settings.frameCount))) of \(model.settings.frameCount)")
                        .font(.callout)
                }
                Button("Cancel") { model.cancelExport() }
            }
        } else {
            HStack {
                if let last = model.lastExport {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([last]) }
                }
                Spacer()
                Button("Export Movie…") { model.export() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
    }
}

/// App settings: the music folder whose tracks the Music menu lists.
struct SettingsView: View {
    @AppStorage(MusicLibrary.folderKey) private var musicFolder = ""

    var body: some View {
        Form {
            LabeledContent("Music folder") {
                HStack {
                    Text(musicFolder.isEmpty ? "None" : (musicFolder as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Choose…") { chooseFolder() }
                }
            }
            Text("Tracks in this folder appear in the Music menu next to the built-in tracks.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 480)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
            musicFolder = url.path
        }
    }
}

/// Gray and white squares behind a transparent preview, as in image editors.
struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let square: CGFloat = 12
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            for row in 0..<Int(size.height / square) + 1 {
                for column in 0..<Int(size.width / square) + 1 where (row + column) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(column) * square, y: CGFloat(row) * square, width: square, height: square)
                    context.fill(Path(rect), with: .color(Color(white: 0.85)))
                }
            }
        }
    }
}
