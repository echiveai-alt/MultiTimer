import AppKit

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        NSColor(calibratedRed: 0.10, green: 0.38, blue: 0.33, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 924, height: 924), xRadius: 208, yRadius: 208).fill()
        NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.88, alpha: 1).setStroke()
        let circle = NSBezierPath(ovalIn: NSRect(x: 246, y: 203, width: 532, height: 532))
        circle.lineWidth = 57
        circle.stroke()
        let top = NSBezierPath()
        top.lineCapStyle = .round
        top.lineWidth = 56
        top.move(to: NSPoint(x: 442, y: 825))
        top.line(to: NSPoint(x: 582, y: 825))
        top.move(to: NSPoint(x: 512, y: 820))
        top.line(to: NSPoint(x: 512, y: 768))
        top.stroke()
        let hand = NSBezierPath()
        hand.lineCapStyle = .round
        hand.lineJoinStyle = .round
        hand.lineWidth = 48
        hand.move(to: NSPoint(x: 512, y: 643))
        hand.line(to: NSPoint(x: 512, y: 468))
        hand.line(to: NSPoint(x: 638, y: 398))
        hand.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let data = bitmap.representation(using: .png, properties: [:])!
        let suffix = scale == 2 ? "@2x" : ""
        try data.write(to: destination.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
