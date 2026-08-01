// Renders the FlowVoice app icon as a 1024x1024 PNG.
// Usage: swift scripts/render-icon.swift <output.png>
import AppKit
import CoreGraphics

let size: CGFloat = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size),
    bitsPerComponent: 8, bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

// Full-bleed artwork: macOS 26 masks the icon into its squircle automatically.
// Background: deep indigo vertical gradient.
let bgGradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0x2E1A6E), rgb(0x150B33)] as CFArray,
    locations: [0, 1]
)!
ctx.drawLinearGradient(
    bgGradient,
    start: CGPoint(x: size / 2, y: size),
    end: CGPoint(x: size / 2, y: 0),
    options: []
)

// Soft radial glow behind the waveform.
let glow = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0x7C5CFF, 0.55), rgb(0x7C5CFF, 0.0)] as CFArray,
    locations: [0, 1]
)!
ctx.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: size / 2, y: size / 2), startRadius: 0,
    endCenter: CGPoint(x: size / 2, y: size / 2), endRadius: 430,
    options: []
)

// Waveform bars: symmetric, rounded caps, vertical cyan-to-violet gradient per bar.
let heights: [CGFloat] = [0.30, 0.52, 0.80, 1.00, 0.80, 0.52, 0.30]
let maxBarHeight: CGFloat = 500
let barWidth: CGFloat = 66
let gap: CGFloat = 42
let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
var x = (size - totalWidth) / 2
let midY = size / 2

let barGradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0x6EE7F9), rgb(0xB9A6FF)] as CFArray,
    locations: [0, 1]
)!

for h in heights {
    let barHeight = maxBarHeight * h
    let rect = CGRect(x: x, y: midY - barHeight / 2, width: barWidth, height: barHeight)
    let path = CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)

    // Glow pass
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setShadow(offset: .zero, blur: 60, color: rgb(0x8B7CFF, 0.85))
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient fill clipped to the bar
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(
        barGradient,
        start: CGPoint(x: x, y: rect.minY),
        end: CGPoint(x: x, y: rect.maxY),
        options: []
    )
    ctx.restoreGState()

    x += barWidth + gap
}

// Subtle top sheen for depth.
let sheen = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0xFFFFFF, 0.10), rgb(0xFFFFFF, 0.0)] as CFArray,
    locations: [0, 1]
)!
ctx.drawLinearGradient(
    sheen,
    start: CGPoint(x: size / 2, y: size),
    end: CGPoint(x: size / 2, y: size * 0.55),
    options: []
)

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: outputPath))
print("wrote \(outputPath)")
