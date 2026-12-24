import Foundation

/// The music the export can use: the tracks built into the app and the tracks in the music
/// folder chosen in Settings.
struct MusicTrack: Identifiable, Hashable {
    let url: URL
    let isBuiltIn: Bool

    var id: URL { url }
    var title: String { url.deletingPathExtension().lastPathComponent }
}

enum MusicLibrary {
    static let audioExtensions: Set<String> = ["m4a", "mp3", "wav", "aif", "aiff", "caf"]
    /// UserDefaults key of the music folder's path.
    static let folderKey = "musicFolderPath"

    /// Audio files in the app's resources (Animate/Resources/Music in the repo).
    static func builtInTracks() -> [MusicTrack] {
        tracks(in: Bundle.main.resourceURL, builtIn: true)
    }

    static func folderTracks() -> [MusicTrack] {
        guard let path = UserDefaults.standard.string(forKey: folderKey), !path.isEmpty else { return [] }
        return tracks(in: URL(fileURLWithPath: path, isDirectory: true), builtIn: false)
    }

    /// The track saved at the last launch, or nil when its file is gone. A built-in track is found
    /// by name, because its path changes when the app is moved or built somewhere else.
    static func findAgain(_ saved: URL) -> URL? {
        if saved.path.contains(".app/Contents/Resources/") {
            return builtInTracks().first { $0.url.lastPathComponent == saved.lastPathComponent }?.url
        }
        // The Track menu selects by URL, so use the folder's own spelling of it.
        if let track = folderTracks().first(where: { $0.url.path == saved.path }) { return track.url }
        return FileManager.default.fileExists(atPath: saved.path) ? saved : nil
    }

    private static func tracks(in folder: URL?, builtIn: Bool) -> [MusicTrack] {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                        options: [.skipsHiddenFiles]) else { return [] }
        return files
            .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { MusicTrack(url: $0, isBuiltIn: builtIn) }
    }
}
