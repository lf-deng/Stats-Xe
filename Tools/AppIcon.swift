import AppKit

// Draw the crossing and returning waveforms in the sketch's 240-point space.
func drawIcon() {
    NSColor(srgbRed: 24/255, green: 27/255, blue: 34/255, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 236, height: 236),
                 xRadius: 54, yRadius: 54).fill()

    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
    let red = NSBezierPath()
    red.move(to: point(26, 120))
    red.curve(to: point(63, 86), controlPoint1: point(46, 120), controlPoint2: point(42, 86))
    red.curve(to: point(120, 155), controlPoint1: point(85, 86), controlPoint2: point(90, 155))
    red.curve(to: point(142, 129), controlPoint1: point(128.67, 155), controlPoint2: point(136, 146.33))

    let blue = NSBezierPath()
    blue.move(to: point(26, 120))
    blue.curve(to: point(61, 155), controlPoint1: point(40, 120), controlPoint2: point(43, 155))
    blue.curve(to: point(120, 86), controlPoint1: point(84, 155), controlPoint2: point(99, 86))
    blue.move(to: point(142, 129))
    blue.curve(to: point(183, 105), controlPoint1: point(168, 129), controlPoint2: point(185, 119))
    blue.curve(to: point(141, 126), controlPoint1: point(180, 82), controlPoint2: point(141, 94))
    blue.curve(to: point(191, 138), controlPoint1: point(141, 159), controlPoint2: point(174, 163))
    blue.curve(to: point(214, 120), controlPoint1: point(197.67, 126), controlPoint2: point(205.33, 120))

    for path in [red, blue] {
        path.lineWidth = 14
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
    }
    NSColor(srgbRed: 1, green: 96/255, blue: 85/255, alpha: 1).setStroke()
    red.stroke()
    NSColor(srgbRed: 41/255, green: 153/255, blue: 1, alpha: 1).setStroke()
    blue.stroke()
}


func render(_ pixels: Int) -> CGImage {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    // Leave a 100-point inset on a 1024-point macOS canvas.
    let side = CGFloat(pixels)
    let inset = side * 100 / 1024
    let factor = (side - 2 * inset) / 236
    context.cgContext.translateBy(x: inset - 2 * factor, y: side - inset + 2 * factor)
    context.cgContext.scaleBy(x: factor, y: -factor)
    drawIcon()
    return bitmap.cgImage!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [16, 32, 128, 256, 512]
guard let destination = CGImageDestinationCreateWithURL(output as CFURL, "com.apple.icns" as CFString,
                                                       sizes.count * 2, nil) else {
    fatalError("Cannot create icon at \\(output.path)")
}
for size in sizes {
    for scale in [1, 2] {
        let properties = [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale]
        CGImageDestinationAddImage(destination, render(size * scale), properties as CFDictionary)
    }
}
guard CGImageDestinationFinalize(destination) else { fatalError("Cannot write ICNS") }
