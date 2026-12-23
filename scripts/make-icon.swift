// Draws the app icon: four colored tiles with a check on the first.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let pixels = points * scale, s = CGFloat(pixels) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    func box(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: side * s, height: side * s),
                     xRadius: radius * s, yRadius: radius * s).fill()
    }
    box(100, 100, 824, 185, NSColor(white: 0.98, alpha: 1))
    box(212, 532, 280, 60, .systemRed)
    box(532, 532, 280, 60, .systemBlue)
    box(212, 212, 280, 60, .systemOrange)
    box(532, 212, 280, 60, .systemGray)
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 278 * s, y: 672 * s))
    check.line(to: NSPoint(x: 332 * s, y: 616 * s))
    check.line(to: NSPoint(x: 430 * s, y: 732 * s))
    check.lineWidth = 42 * s
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor.white.setStroke()
    check.stroke()
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}
