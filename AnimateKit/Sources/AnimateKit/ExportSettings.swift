import Foundation

/// Output presets. HEVC 4K is the default.
public enum OutputFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case hevc4K
    case hevc1080p
    case h264HD

    public enum Codec: Sendable { case hevc, h264 }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hevc4K: "HEVC (H.265) 4K, 3840 × 2160"
        case .hevc1080p: "HEVC (H.265) 1080p, 1920 × 1080"
        case .h264HD: "H.264 1080p, 1920 × 1080 (older, plays everywhere)"
        }
    }

    public var width: Int { self == .hevc4K ? 3840 : 1920 }
    public var height: Int { self == .hevc4K ? 2160 : 1080 }
    public var codec: Codec { self == .h264HD ? .h264 : .hevc }

    /// Average bit rate in bits per second; 60 fps gets half as much again.
    public func bitRate(frameRate: Int) -> Int {
        let base = switch self {
        case .hevc4K: 45_000_000
        // HEVC needs about half of H.264's data for a similar picture.
        case .hevc1080p: 7_000_000
        case .h264HD: 14_000_000
        }
        return frameRate > 30 ? base * 3 / 2 : base
    }
}

/// The file wrapper around the video. The video inside is the same; only where it plays differs.
public enum Container: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Apple's QuickTime movie. Needed for HEVC with transparency; best for Final Cut and Keynote.
    case mov
    /// The standard MPEG-4 file. Plays everywhere: web pages, Windows, Android, social media.
    case mp4

    public var id: String { rawValue }
    public var fileExtension: String { rawValue }
    public var title: String { self == .mov ? ".mov (QuickTime)" : ".mp4 (plays everywhere)" }
}

public struct RGBColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let studioGray = RGBColor(red: 0.90, green: 0.90, blue: 0.91)
}

/// Everything the export settings decide, in one value so presets and saved projects can
/// simply encode it.
public struct ExportSettings: Codable, Equatable, Sendable {
    public var duration: Double = 10
    public var frameRate: Int = 30
    public var motionPath: MotionPathKind = .turntable
    public var format: OutputFormat = .hevc4K
    /// The chosen music file, or nil for a silent clip.
    public var musicURL: URL?
    public var musicFadeOut: Double = 1.5
    public var background: RGBColor = .studioGray
    /// Transparent background instead of the color: HEVC with alpha, only in a .mov.
    public var transparentBackground: Bool = false
    /// The container chosen with the switch; see `effectiveContainer`.
    public var container: Container = .mp4
    /// Loop on: the clip ends where it starts, so it can repeat seamlessly (cyclic paths repeat,
    /// the others play forward and back). Loop off: the path plays once, start to end.
    public var loop: Bool = true
    /// Metadata: a logo in the lower right corner of every frame.
    public var showLogo: Bool = false
    public var logoURL: URL?
    /// Metadata: a copyright line in the lower left corner of every frame, also written into
    /// the movie's copyright field.
    public var showCopyright: Bool = false
    public var copyrightText: String = ""
    /// Turn the model upright for files exported Z-up (rotates -90° about X).
    public var zUp: Bool = false

    public static let frameRates = [30, 60]

    /// Only HEVC carries transparency; H.264 has no alpha channel.
    public var canBeTransparent: Bool { format.codec == .hevc }
    public var isTransparent: Bool { transparentBackground && canBeTransparent }

    /// The container actually written: HEVC with transparency always goes into a .mov,
    /// because an .mp4 cannot carry the alpha channel.
    public var effectiveContainer: Container { isTransparent ? .mov : container }

    /// True when something is drawn over the rendered frames.
    public var hasOverlay: Bool { logoIsShown || copyrightIsShown }
    public var logoIsShown: Bool { showLogo && logoURL != nil }
    public var copyrightIsShown: Bool {
        showCopyright && !copyrightText.trimmingCharacters(in: .whitespaces).isEmpty
    }
    public static let durationRange: ClosedRange<Double> = 3...60

    public init() {}

    /// Reads saved settings value by value: one that is missing or no longer valid (saved by an
    /// older or newer version of the app) gets its standard value, and the others are kept.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ standard: T) -> T {
            (try? values.decode(T.self, forKey: key)) ?? standard
        }
        let standard = ExportSettings()
        duration = min(max(read(.duration, standard.duration), Self.durationRange.lowerBound), Self.durationRange.upperBound)
        let savedFrameRate = read(.frameRate, standard.frameRate)
        frameRate = Self.frameRates.contains(savedFrameRate) ? savedFrameRate : standard.frameRate
        motionPath = read(.motionPath, standard.motionPath)
        format = read(.format, standard.format)
        musicURL = try? values.decode(URL.self, forKey: .musicURL)
        musicFadeOut = read(.musicFadeOut, standard.musicFadeOut)
        background = read(.background, standard.background)
        transparentBackground = read(.transparentBackground, standard.transparentBackground)
        container = read(.container, standard.container)
        loop = read(.loop, standard.loop)
        showLogo = read(.showLogo, standard.showLogo)
        logoURL = try? values.decode(URL.self, forKey: .logoURL)
        showCopyright = read(.showCopyright, standard.showCopyright)
        copyrightText = read(.copyrightText, standard.copyrightText)
        zUp = read(.zUp, standard.zUp)
    }

    /// Number of frames to render; at least two so t runs from 0 to 1.
    public var frameCount: Int { max(2, Int((duration * Double(frameRate)).rounded())) }

    /// Where frame `index` sits in the clip, 0...1. A looping clip stops one frame short of 1,
    /// because frame 0 follows it, so no frame is shown twice.
    public func clipFraction(ofFrame index: Int) -> Double {
        loop ? Double(index) / Double(frameCount) : Double(index) / Double(frameCount - 1)
    }

    /// Time on the motion path, 0...1, at a point of the clip, 0...1.
    public func pathTime(atClipFraction u: Double) -> Double {
        let u = min(max(u, 0), 1)
        switch (loop, motionPath.isCyclic) {
        case (true, true): return u
        // A cyclic path played once speeds up and slows down instead of starting at full speed.
        case (false, true): return Easing.inOut(u)
        // Forward, then back: the non-cyclic paths are eased, so the turn is smooth.
        case (true, false): return u < 0.5 ? 2 * u : 2 - 2 * u
        case (false, false): return u
        }
    }

    public func pathTime(ofFrame index: Int) -> Double {
        pathTime(atClipFraction: clipFraction(ofFrame: index))
    }
}

/// Where the logo and the copyright line sit in a frame. Sizes scale with the frame height, so
/// the 4K movie, the 1080p movie and the preview look the same. Coordinates have their origin
/// in the lower left corner.
public enum OverlayLayout {
    /// Distance from the frame's edges, as a fraction of the frame height.
    public static let marginFraction = 0.04
    /// Logo height as a fraction of the frame height; very wide logos are limited in width.
    public static let logoHeightFraction = 0.08
    public static let logoMaxWidthFraction = 0.3
    /// Copyright text size as a fraction of the frame height.
    public static let textSizeFraction = 0.022

    public struct Box: Equatable, Sendable {
        public var x, y, width, height: Double
    }

    /// The logo's box in the lower right corner, keeping its aspect ratio (width / height).
    public static func logoBox(frameWidth: Int, frameHeight: Int, logoAspect: Double) -> Box {
        let w = Double(frameWidth), h = Double(frameHeight)
        let margin = h * marginFraction
        var height = h * logoHeightFraction
        var width = height * max(logoAspect, 0.01)
        if width > w * logoMaxWidthFraction {
            width = w * logoMaxWidthFraction
            height = width / max(logoAspect, 0.01)
        }
        return Box(x: w - margin - width, y: margin, width: width, height: height)
    }

    /// Font size and baseline start of the copyright line in the lower left corner.
    public static func copyrightOrigin(frameHeight: Int) -> (x: Double, y: Double, fontSize: Double) {
        let h = Double(frameHeight)
        return (h * marginFraction, h * marginFraction, h * textSizeFraction)
    }
}

/// When the music fades out: the last `fade` seconds of the clip, shortened for short clips.
public struct MusicTiming: Equatable, Sendable {
    public var fadeStart: Double
    public var fadeDuration: Double

    public init(clipDuration: Double, fade: Double) {
        let f = max(0, min(fade, clipDuration / 2))
        fadeStart = clipDuration - f
        fadeDuration = f
    }
}
