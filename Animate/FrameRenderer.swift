import AnimateKit
import CoreImage
import CoreVideo
import Metal
import RealityKit

/// Renders frames of the normalized model offscreen with RealityKit's RealityRenderer, one at a
/// time and independent of the screen. The export and the preview both use it, so the preview
/// shows exactly what lands in the file.
@MainActor
final class FrameRenderer {
    static let fieldOfView: Float = 30

    let width: Int
    let height: Int
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let renderer: RealityRenderer
    private let camera = PerspectiveCamera()
    private let turntable: Entity
    /// RealityKit draws here; each frame is then copied into the encoder's pixel buffer.
    private let colorTexture: MTLTexture
    private let textureCache: CVMetalTextureCache
    private var path: any MotionPath
    /// Logo and copyright, drawn over each frame; nil when both are off.
    private var overlay: CGImage?

    init(model: Entity, width: Int, height: Int, settings: ExportSettings) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw RenderError.noMetal
        }
        self.device = device
        self.queue = queue
        self.width = width
        self.height = height
        path = settings.motionPath.path
        overlay = Overlay.makeImage(settings: settings, width: width, height: height)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw RenderError.noMetal }
        colorTexture = texture

        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard let cache else { throw RenderError.noMetal }
        textureCache = cache

        renderer = try RealityRenderer()
        renderer.cameraSettings.antialiasing = .multisample4X
        renderer.cameraSettings.colorBackground = .color(Self.backgroundColor(for: settings))

        turntable = model.clone(recursive: true)
        renderer.entities.append(turntable)

        camera.camera.fieldOfViewInDegrees = Self.fieldOfView
        camera.camera.near = 0.01
        camera.camera.far = 100
        for light in Self.studioLights() { camera.addChild(light) }
        renderer.entities.append(camera)
        renderer.activeCamera = camera
    }

    /// Background, motion path and overlay can change between previews without reloading the model.
    func apply(_ settings: ExportSettings) {
        path = settings.motionPath.path
        overlay = Overlay.makeImage(settings: settings, width: width, height: height)
        renderer.cameraSettings.colorBackground = .color(Self.backgroundColor(for: settings))
    }

    /// Renders the frame at normalized time t into a BGRA pixel buffer of this renderer's size.
    func render(t: Double, into pixelBuffer: CVPixelBuffer) async throws {
        let pose = path.pose(at: t, fieldOfViewDegrees: Self.fieldOfView)
        let m = Framing.lookAt(position: pose.position, target: pose.target)
        camera.transform = Transform(matrix: simd_float4x4(columns: (
            SIMD4(m.right, 0), SIMD4(m.up, 0), SIMD4(m.back, 0), SIMD4(m.position, 1))))
        turntable.orientation = simd_quatf(angle: pose.modelYaw, axis: [0, 1, 0])

        try await draw()

        // Keep the CVMetalTexture alive until the copy has finished.
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
        guard status == kCVReturnSuccess, let cvTexture, let target = CVMetalTextureGetTexture(cvTexture),
              let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else {
            throw RenderError.pixelBuffer
        }
        blit.copy(from: colorTexture, to: target)
        blit.endEncoding()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            commands.addCompletedHandler { _ in done.resume() }
            commands.commit()
        }
        withExtendedLifetime(cvTexture) {}
        if let overlay { Overlay.draw(overlay, into: pixelBuffer) }
    }

    /// A still of the frame at time t, for the preview.
    func image(t: Double) async throws -> CGImage {
        let buffer = try Self.makePixelBuffer(width: width, height: height)
        try await render(t: t, into: buffer)
        guard let image = Self.ciContext.createCGImage(CIImage(cvPixelBuffer: buffer),
                                                       from: CGRect(x: 0, y: 0, width: width, height: height)) else {
            throw RenderError.pixelBuffer
        }
        return image
    }

    private func draw() async throws {
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: colorTexture))
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            do {
                try renderer.updateAndRender(deltaTime: 0, cameraOutput: output, whenScheduled: nil,
                                             onComplete: { _ in done.resume() },
                                             actionsBeforeRender: [], actionsAfterRender: [])
            } catch {
                done.resume(throwing: error)
            }
        }
    }

    /// Key, fill and rim light, attached to the camera so the model is always lit from the
    /// viewer's side, whichever way the camera moves.
    private static func studioLights() -> [Entity] {
        func light(_ intensity: Float, from position: Vec3) -> Entity {
            let light = DirectionalLight()
            light.light.intensity = intensity
            // A directional light shines along its -Z axis: point it from `position` toward
            // the model, which sits in front of the camera.
            let m = Framing.lookAt(position: position, target: Vec3(0, 0, -3))
            light.transform = Transform(matrix: simd_float4x4(columns: (
                SIMD4(m.right, 0), SIMD4(m.up, 0), SIMD4(m.back, 0), SIMD4(m.position, 1))))
            return light
        }
        return [
            light(3000, from: Vec3(-2, 2.5, 0)),  // key, upper left
            light(1200, from: Vec3(2.5, 0.5, 0)), // fill, right
            light(1800, from: Vec3(0, 3, -6)),    // rim, behind and above
        ]
    }

    /// The color behind the model, or fully transparent for HEVC with alpha.
    private static func backgroundColor(for settings: ExportSettings) -> CGColor {
        settings.isTransparent ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) : settings.background.cgColor
    }

    static func makePixelBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                            pixelBufferAttributes(width: width, height: height) as CFDictionary, &buffer)
        guard let buffer else { throw RenderError.pixelBuffer }
        return buffer
    }

    /// BGRA, IOSurface-backed and Metal compatible, so Metal and the encoder share memory.
    static func pixelBufferAttributes(width: Int, height: Int) -> [String: Any] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
    }

    private static let ciContext = CIContext()

    enum RenderError: LocalizedError {
        case noMetal
        case pixelBuffer

        var errorDescription: String? {
            switch self {
            case .noMetal: "Metal is not available on this Mac."
            case .pixelBuffer: "A video frame could not be created."
            }
        }
    }
}

extension RGBColor {
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}
