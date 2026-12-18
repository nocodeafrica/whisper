import AppKit
import CoreText

// Keep the illustration clear of Finder's draggable icons and their file names.
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let font = URL(fileURLWithPath: "Sources/FlowVoice/Resources/Fonts/Geist.ttf")
CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
let w = 660
let h = 410
let graphite = NSColor(srgbRed: 0.13, green: 0.11, blue: 0.10, alpha: 1)
let tangerine = NSColor(srgbRed: 0.99, green: 0.31, blue: 0.085, alpha: 1)
for scale in 1...2 {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    let rect = NSRect(x: 0, y: 0, width: w, height: h)
    let paper = NSGradient(
        colors: [
            NSColor(srgbRed: 1, green: 0.994, blue: 0.98, alpha: 1),
            NSColor(srgbRed: 1, green: 0.976, blue: 0.95, alpha: 1),
            NSColor(srgbRed: 1, green: 0.856, blue: 0.751, alpha: 1),
        ], atLocations: [0, 0.69, 1], colorSpace: .sRGB)!
    paper.draw(in: rect, angle: -90)
    func type(_ copy: String, named: String, size: CGFloat, y: CGFloat, kern: CGFloat, color: NSColor) {
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont(name: "Geist-" + named, size: size) ?? NSFont.systemFont(ofSize: size),
            .foregroundColor: color, .kern: kern,
        ]
        let text = NSAttributedString(string: copy, attributes: style)
        text.draw(at: NSPoint(x: 330 - text.size().width / 2, y: 410 - y - text.size().height / 2))
    }
    type("Install FlowVoice", named: "SemiBold", size: 32, y: 64, kern: -1.45, color: graphite)
    type(
        "Drag FlowVoice into Applications to get started.", named: "Regular", size: 16, y: 103,
        kern: -0.3, color: graphite.withAlphaComponent(0.72))
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 300, y: 202))
    arrow.line(to: NSPoint(x: 360, y: 202))
    arrow.move(to: NSPoint(x: 345, y: 217))
    arrow.line(to: NSPoint(x: 360, y: 202))
    arrow.line(to: NSPoint(x: 345, y: 187))
    arrow.lineWidth = 3
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    tangerine.setStroke()
    arrow.stroke()
    for layer in 0...52 {
        let f = Double(layer) / 52
        let path = NSBezierPath()
        for x in stride(from: 0, through: w, by: 2) {
            let t = Double(x) / Double(w)
            let a = 24 * sin(10 * t - 0.9) + 13 * cos(21 * t + 2)
            let b = 13 * cos(14 * t + 0.6) - 10 * sin(21 * t)
            let y = 35 + a * (1 - f) + b * f + 16 * sin(f * Double.pi) * cos(20 * t)
            let point = NSPoint(x: CGFloat(x), y: y)
            if x == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        let tint = NSColor(srgbRed: 1, green: 0.24 + f * 0.27, blue: 0.08, alpha: 0.56 - 0.28 * sin(f * Double.pi))
        tint.setStroke()
        path.lineWidth = 0.65
        path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 1 ? "" : "@2x"
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appending(path: "Install\(suffix).png"))
}
