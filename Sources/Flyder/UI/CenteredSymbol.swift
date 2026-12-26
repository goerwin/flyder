import AppKit

extension NSImage {
    /// An SF Symbol exactly in the middle of a square. Symbols come with uneven space around
    /// them, which leaves a button's icon up to a point off.
    static func centeredSymbol(_ name: String, configuration: SymbolConfiguration, side: CGFloat) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return nil }
        let drawn = symbol.drawnBounds
        let origin = NSPoint(x: side / 2 - drawn.midX, y: side / 2 - drawn.midY)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            symbol.draw(in: NSRect(origin: origin, size: symbol.size))
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The part of the image with something drawn, to half a point.
    private var drawnBounds: NSRect {
        let scale = 2
        let width = Int(size.width.rounded(.up)) * scale, height = Int(size.height.rounded(.up)) * scale
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return NSRect(origin: .zero, size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        var bounds = NSRect.null
        for y in 0..<height {
            for x in 0..<width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                bounds = bounds.union(NSRect(x: x, y: height - 1 - y, width: 1, height: 1))
            }
        }
        guard !bounds.isNull else { return NSRect(origin: .zero, size: size) }
        return bounds.applying(CGAffineTransform(scaleX: 1 / CGFloat(scale), y: 1 / CGFloat(scale)))
    }
}
