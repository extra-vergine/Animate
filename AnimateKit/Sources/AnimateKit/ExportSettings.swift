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
        case .hevc4K: "HEVC 4K (3840 × 2160)"
        case .hevc1080p: "HEVC 1080p (1920 × 1080)"
        case .h264HD: "H.264 1080p (1920 × 1080)"
        }
    }

    public var width: Int { self == .hevc4K ? 3840 : 1920 }
    public var height: Int { self == .hevc4K ? 2160 : 1080 }
    public var codec: Codec { self == .h264HD ? .h264 : .hevc }

    /// Average bit rate in bits per second; 60 fps gets half as much again.
    public func bitRate(frameRate: Int) -> Int {
        let base = self == .hevc4K ? 45_000_000 : 14_000_000
        return frameRate > 30 ? base * 3 / 2 : base
    }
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
    /// Turn the model upright for files exported Z-up (rotates -90° about X).
    public var zUp: Bool = false

    public static let frameRates = [30, 60]
    public static let durationRange: ClosedRange<Double> = 3...60

    public init() {}

    /// Number of frames to render; at least two so t runs from 0 to 1.
    public var frameCount: Int { max(2, Int((duration * Double(frameRate)).rounded())) }

    /// Normalized time of frame `index`, 0 for the first frame and 1 for the last.
    /// A turntable ends one frame short of a full turn so the clip loops without a repeated frame.
    public func time(ofFrame index: Int) -> Double {
        if motionPath == .turntable { return Double(index) / Double(frameCount) }
        return Double(index) / Double(frameCount - 1)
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
