import AnimateKit
import AppKit
import CoreVideo

/// The logo and copyright line drawn over every frame. Built once per frame size as a
/// transparent image, then drawn into each frame's pixel buffer, so the preview and the
/// movie show the same thing.
enum Overlay {
    static func makeImage(settings: ExportSettings, width: Int, height: Int) -> CGImage? {
        guard settings.hasOverlay, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: bitmapInfo) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

        if settings.logoIsShown, let url = settings.logoURL, let logo = NSImage(contentsOf: url),
           logo.size.width > 0, logo.size.height > 0 {
            let box = OverlayLayout.logoBox(frameWidth: width, frameHeight: height,
                                            logoAspect: logo.size.width / logo.size.height)
            // NSImage draws PDF and SVG logos as vectors, sharp at 4K.
            logo.draw(in: NSRect(x: box.x, y: box.y, width: box.width, height: box.height))
        }

        if settings.copyrightIsShown {
            let place = OverlayLayout.copyrightOrigin(frameHeight: height)
            let text = NSAttributedString(string: settings.copyrightText, attributes: [
                .font: NSFont.systemFont(ofSize: place.fontSize, weight: .medium),
                .foregroundColor: textColor(on: settings.background),
            ])
            text.draw(at: NSPoint(x: place.x, y: place.y))
        }
        return context.makeImage()
    }

    /// Draws the overlay over a rendered BGRA frame.
    static func draw(_ overlay: CGImage, into pixelBuffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        let width = CVPixelBufferGetWidth(pixelBuffer), height = CVPixelBufferGetHeight(pixelBuffer)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(pixelBuffer), width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                                      space: space, bitmapInfo: bitmapInfo) else { return }
        context.draw(overlay, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// BGRA with premultiplied alpha, the layout of the encoder's pixel buffers.
    private static let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    /// Dark text on a light background, white text on a dark one.
    private static func textColor(on background: AnimateKit.RGBColor) -> NSColor {
        let luminance = 0.2126 * background.red + 0.7152 * background.green + 0.0722 * background.blue
        return luminance > 0.5 ? NSColor(white: 0.12, alpha: 0.85) : NSColor(white: 1, alpha: 0.9)
    }
}
