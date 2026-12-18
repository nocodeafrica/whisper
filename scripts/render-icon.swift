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

// macOS masks the full-bleed icon. Match the warm graphite recorder.
let background = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0x42342F), rgb(0x1B1919), rgb(0x111012)] as CFArray,
    locations: [0, 0.64, 1])!
ctx.drawLinearGradient(background, start: CGPoint(x: 240, y: size), end: CGPoint(x: 760, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
let light = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0xFD5321, 0.32), rgb(0xFA4D21, 0)] as CFArray, locations: [0, 1])!
let center = CGPoint(x: size / 2, y: size / 2)
ctx.drawRadialGradient(light, startCenter: center, startRadius: 0, endCenter: center, endRadius: 540, options: [])
let signal = CGGradient(
    colorsSpace: colorSpace,
    colors: [rgb(0xFF9D51), rgb(0xFF5B22), rgb(0xFC3613)] as CFArray,
    locations: [0, 0.5, 1])!
ctx.translateBy(x: 512, y: 512)
ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.19, d: 1, tx: 0, ty: 0))
for (index, height) in [CGFloat(126), 340, 594, 290, 126].enumerated() {
    let x = CGFloat(index - 2) * 143
    let rect = CGRect(x: x - 48, y: -height / 2 - 48, width: 96, height: height + 96)
    let bar = CGPath(roundedRect: rect, cornerWidth: 48, cornerHeight: 48, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 32, color: rgb(0xFF5216, 0.31))
    ctx.addPath(bar)
    ctx.setFillColor(rgb(0xFF5B22))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(bar)
    ctx.clip()
    ctx.drawLinearGradient(signal, start: CGPoint(x: 0, y: 350), end: CGPoint(x: 0, y: -350), options: [])
    ctx.restoreGState()
}

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: outputPath))
print("wrote \(outputPath)")
