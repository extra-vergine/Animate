import Foundation
import RealityKit

/// Loads a USD file with RealityKit and normalizes it: centered at the origin, scaled to a
/// bounding radius of 1 and, for Z-up files, turned upright. Every motion path frames a
/// radius-1 model, so a PCB exported in millimeters and an enclosure in meters look the same.
enum ModelLoader {
    static let fileExtensions: Set<String> = ["usdz", "usd", "usda", "usdc"]

    static func canOpen(_ url: URL) -> Bool {
        fileExtensions.contains(url.pathExtension.lowercased())
    }

    /// Returns the turntable entity: its yaw is what the turntable path turns.
    @MainActor
    static func load(_ url: URL, zUp: Bool) async throws -> Entity {
        guard canOpen(url) else { throw LoadError.unsupported(url.pathExtension) }
        let model = try await Entity(contentsOf: url)

        let upright = Entity()
        upright.name = "Upright"
        upright.addChild(model)
        if zUp {
            upright.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        }
        let bounds = upright.visualBounds(relativeTo: nil)
        guard !bounds.isEmpty, bounds.boundingRadius > 0 else { throw LoadError.empty }
        upright.position = -bounds.center

        let normalizer = Entity()
        normalizer.name = "Normalizer"
        normalizer.scale = SIMD3(repeating: 1 / bounds.boundingRadius)
        normalizer.addChild(upright)

        let turntable = Entity()
        turntable.name = "Turntable"
        turntable.addChild(normalizer)
        return turntable
    }

    enum LoadError: LocalizedError {
        case unsupported(String)
        case empty

        var errorDescription: String? {
            switch self {
            case .unsupported(let ext): "Animate opens USD files (.usdz, .usd, .usda, .usdc), not .\(ext)."
            case .empty: "The file has no visible geometry."
            }
        }
    }
}
