import Foundation

/// Small vector helpers on the standard library's SIMD3<Float>, so the motion paths need
/// neither Apple's simd module nor RealityKit and can be tested on Linux. The app passes
/// these values straight to RealityKit, which uses the same type.
public typealias Vec3 = SIMD3<Float>

public extension SIMD3 where Scalar == Float {
    func dot(_ other: Vec3) -> Float { (self * other).sum() }

    func cross(_ other: Vec3) -> Vec3 {
        Vec3(y * other.z - z * other.y,
             z * other.x - x * other.z,
             x * other.y - y * other.x)
    }

    var length: Float { dot(self).squareRoot() }

    var normalized: Vec3 {
        let l = length
        return l > 0 ? self / l : self
    }
}

public func radians(_ degrees: Float) -> Float { degrees * .pi / 180 }
