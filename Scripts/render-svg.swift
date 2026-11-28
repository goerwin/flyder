import AppKit

// Renders an SVG to a square PNG: render-svg.swift <in.svg> <out.png> <pixels>
let args = CommandLine.arguments
guard args.count == 4, let image = NSImage(contentsOfFile: args[1]), let pixels = Int(args[3]),
      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else {
    FileHandle.standardError.write(Data("usage: render-svg.swift <in.svg> <out.png> <pixels>\n".utf8)); exit(1)
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
