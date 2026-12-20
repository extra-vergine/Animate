import Foundation

/// Where the camera is and where it looks for one frame. The model is normalized first:
/// centered at the origin and scaled to a bounding radius of 1.
public struct CameraPose: Equatable, Sendable {
    public var position: Vec3
    public var target: Vec3
    /// Rotation of the model about the vertical axis, in radians.
    public var modelYaw: Float

    public init(position: Vec3, target: Vec3, modelYaw: Float = 0) {
        self.position = position
        self.target = target
        self.modelYaw = modelYaw
    }
}

/// A motion path is a pure function of normalized time t in 0...1, so the preview and the
/// export always produce the same frames.
public protocol MotionPath: Sendable {
    func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose
}

public enum Easing {
    /// Smoothstep: starts and stops with zero speed.
    public static func inOut(_ t: Double) -> Double {
        let x = min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }
}

public enum Framing {
    /// Camera distance at which a unit bounding sphere fills `fill` of the vertical field of view.
    public static func distance(fieldOfViewDegrees: Float, fill: Float = 0.7) -> Float {
        let halfAngle = radians(fieldOfViewDegrees) / 2
        return 1 / sin(halfAngle * fill)
    }

    /// Columns of the camera-to-world matrix for a camera at `position` looking at `target`.
    /// RealityKit cameras look along their local -Z axis, so column 2 points back at the camera.
    public static func lookAt(position: Vec3, target: Vec3, up: Vec3 = Vec3(0, 1, 0))
        -> (right: Vec3, up: Vec3, back: Vec3, position: Vec3)
    {
        let back = (position - target).normalized
        var right = up.cross(back)
        if right.length < 1e-5 { right = Vec3(1, 0, 0) }
        right = right.normalized
        return (right, back.cross(right), back, position)
    }
}

/// The camera moves the user can pick.
public enum MotionPathKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case turntable
    case orbit
    case flyOver

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .turntable: "Turntable"
        case .orbit: "Orbit"
        case .flyOver: "Fly-over"
        }
    }

    public var summary: String {
        switch self {
        case .turntable: "The model turns once while the camera stays still. Loops seamlessly."
        case .orbit: "The camera circles the model once, rising a little halfway."
        case .flyOver: "The camera sweeps low across the model from corner to corner."
        }
    }

    public var path: any MotionPath {
        switch self {
        case .turntable: TurntablePath()
        case .orbit: OrbitPath()
        case .flyOver: FlyOverPath()
        }
    }
}

/// Fixed camera, the model turns 360° at constant speed so the clip loops.
public struct TurntablePath: MotionPath {
    public var elevationDegrees: Float = 20

    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let e = radians(elevationDegrees)
        return CameraPose(position: Vec3(0, d * sin(e), d * cos(e)),
                          target: .zero,
                          modelYaw: Float(t) * 2 * .pi)
    }
}

/// The camera circles the model once while rising from 25° to 45° and back.
public struct OrbitPath: MotionPath {
    public var lowDegrees: Float = 25
    public var highDegrees: Float = 45

    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let azimuth = Float(t) * 2 * .pi
        let wave = (1 - cos(Float(t) * 2 * .pi)) / 2 // 0 → 1 → 0
        let e = radians(lowDegrees + (highDegrees - lowDegrees) * wave)
        return CameraPose(position: Vec3(d * cos(e) * sin(azimuth), d * sin(e), d * cos(e) * cos(azimuth)),
                          target: .zero)
    }
}

/// The camera sweeps low across the model from one corner to the opposite one, looking down
/// and a little ahead, eased so it starts and stops gently. It passes to the side of the
/// center, so it never looks straight down.
public struct FlyOverPath: MotionPath {
    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let s = Float(Easing.inOut(t))
        let along = Vec3(1, 0, -1).normalized
        let side = Vec3(1, 0, 1).normalized
        let u = (s * 2 - 1) * 0.9 * d
        let position = along * u + side * (0.45 * d) + Vec3(0, 0.55 * d, 0)
        return CameraPose(position: position, target: along * (u * 0.25))
    }
}
