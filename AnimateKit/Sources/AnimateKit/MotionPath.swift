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
    case pendulum
    case flyOver
    case heroReveal
    case topDownTilt
    case spiralRise

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .turntable: "Turntable"
        case .orbit: "Orbit"
        case .pendulum: "Pendulum"
        case .flyOver: "Fly-over"
        case .heroReveal: "Hero reveal"
        case .topDownTilt: "Top-down tilt"
        case .spiralRise: "Spiral rise"
        }
    }

    public var summary: String {
        switch self {
        case .turntable: "The model turns once while the camera stays still."
        case .orbit: "The camera circles the model once, rising a little halfway."
        case .pendulum: "The camera swings gently left and right in front of the model."
        case .flyOver: "The camera sweeps low across the model from corner to corner."
        case .heroReveal: "Starts close on a detail, then pulls back and rises to the full view."
        case .topDownTilt: "Starts straight above like a layout plot, then tilts down into 3D."
        case .spiralRise: "The camera circles once while rising from the side to high above."
        }
    }

    /// A cyclic path ends where it starts, so it loops by simply repeating. The others loop
    /// by playing forward and then back.
    public var isCyclic: Bool {
        switch self {
        case .turntable, .orbit, .pendulum: true
        case .flyOver, .heroReveal, .topDownTilt, .spiralRise: false
        }
    }

    public var path: any MotionPath {
        switch self {
        case .turntable: TurntablePath()
        case .orbit: OrbitPath()
        case .pendulum: PendulumPath()
        case .flyOver: FlyOverPath()
        case .heroReveal: HeroRevealPath()
        case .topDownTilt: TopDownTiltPath()
        case .spiralRise: SpiralRisePath()
        }
    }
}

/// A camera position on a sphere around the model: azimuth 0 looks from the front (+Z),
/// positive azimuth moves to the right, elevation 0 is level and 90 is straight above.
func spherical(distance d: Float, azimuthDegrees: Float, elevationDegrees: Float) -> Vec3 {
    let a = radians(azimuthDegrees), e = radians(elevationDegrees)
    return Vec3(d * cos(e) * sin(a), d * sin(e), d * cos(e) * cos(a))
}

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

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

/// The camera swings 40° to each side of a front three-quarter view and back, once per clip.
public struct PendulumPath: MotionPath {
    public var swingDegrees: Float = 40
    public var elevationDegrees: Float = 25

    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let azimuth = swingDegrees * sin(Float(t) * 2 * .pi)
        return CameraPose(position: spherical(distance: d, azimuthDegrees: azimuth, elevationDegrees: elevationDegrees),
                          target: .zero)
    }
}

/// Starts close and low on a detail at the front right, then pulls back and rises to a full
/// three-quarter view.
public struct HeroRevealPath: MotionPath {
    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let s = Float(Easing.inOut(t))
        let detail = Vec3(0.35, 0, 0.35)
        let target = detail * (1 - s)
        let position = target + spherical(distance: d * mix(0.55, 1, s),
                                          azimuthDegrees: mix(15, 35, s),
                                          elevationDegrees: mix(10, 30, s))
        return CameraPose(position: position, target: target)
    }
}

/// Starts looking straight down at the model, like a board layout plot, then tilts down into
/// a perspective three-quarter view.
public struct TopDownTiltPath: MotionPath {
    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let s = Float(Easing.inOut(t))
        return CameraPose(position: spherical(distance: d, azimuthDegrees: mix(0, 30, s),
                                              elevationDegrees: mix(89, 25, s)),
                          target: .zero)
    }
}

/// The camera circles once while rising from 10° to 60° and moving a little closer.
public struct SpiralRisePath: MotionPath {
    public init() {}

    public func pose(at t: Double, fieldOfViewDegrees: Float) -> CameraPose {
        let d = Framing.distance(fieldOfViewDegrees: fieldOfViewDegrees)
        let s = Float(Easing.inOut(t))
        return CameraPose(position: spherical(distance: d * mix(1.15, 0.85, s),
                                              azimuthDegrees: 360 * s,
                                              elevationDegrees: mix(10, 60, s)),
                          target: .zero)
    }
}
