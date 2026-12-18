import SwiftUI

// MARK: - Style + accent

enum WaveformStyle: String, CaseIterable, Identifiable, Codable {
    case silk, oscilloscope, siri, ribbon, orb, radial, particles, dotMatrix, glowPill, ink

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .silk: return "Silk"
        case .oscilloscope: return "Oscilloscope"
        case .siri: return "Equalizer"
        case .ribbon: return "Fluid Ribbon"
        case .orb: return "Liquid Orb"
        case .radial: return "Radial Burst"
        case .particles: return "Particle Field"
        case .dotMatrix: return "Dot Matrix"
        case .glowPill: return "Glow Pill"
        case .ink: return "Ink Wave"
        }
    }
}

enum WaveformAccent {
    static let presets: [(name: String, hex: String)] = [
        ("Ember", "#FF5127"),
        ("Mint", "#35E0C8"),
        ("Indigo", "#7C8CFF"),
        ("Coral", "#FF7A8A"),
        ("Amber", "#FFC24B"),
        ("Violet", "#C58CFF"),
    ]
    static let defaultHex = "#FF5127"
}

extension Color {
    init(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var n: UInt64 = 0
        Scanner(string: s).scanHexInt64(&n)
        let r = Double((n >> 16) & 0xFF) / 255
        let g = Double((n >> 8) & 0xFF) / 255
        let b = Double(n & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

// MARK: - Engine
//
// One 30fps clock. Each tick: spring-smooth the incoming level (fast attack,
// slow release), push into a scrolling history buffer, advance a phase used by
// the time-based styles. `synthetic` self-drives a speech-like envelope so
// settings previews animate without a live mic.

@MainActor
final class WaveformEngine: ObservableObject {
    @Published private(set) var frame = 0

    var target: CGFloat = 0
    var synthetic = false

    private(set) var history: [CGFloat]
    private(set) var energy: CGFloat = 0
    private(set) var phase: CGFloat = 0

    private var smoothed: CGFloat = 0
    private let capacity = 100
    private var timer: Timer?

    init() {
        history = Array(repeating: 0, count: capacity)
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        smoothed = 0
        energy = 0
        history = Array(repeating: 0, count: capacity)
        frame &+= 1
    }

    private func tick() {
        phase += 1.0 / 30.0

        let raw: CGFloat = synthetic ? synthAmp(phase) : max(0, min(1, target))
        let coeff: CGFloat = raw > smoothed ? 0.55 : 0.12
        smoothed += (raw - smoothed) * coeff
        energy += (smoothed - energy) * 0.2

        let idle = (sin(phase * 0.9) * 0.5 + 0.5) * 0.06
        let value = max(smoothed, idle * (1 - smoothed))

        history.append(value)
        if history.count > capacity { history.removeFirst() }

        frame &+= 1
    }

    private func synthAmp(_ time: CGFloat) -> CGFloat {
        var s: CGFloat = 0
        s += max(0, sin(time * 3.1)) * 0.5
        s += max(0, sin(time * 5.7 + 1.3)) * 0.3
        s += max(0, sin(time * 11.9 + 2.1)) * 0.16
        s *= 0.55 + 0.45 * sin(time * 0.7)
        return min(1, 0.06 + s)
    }

    /// Immutable value copy safe to read off the main actor (in the Canvas closure).
    func snapshot() -> WaveSnapshot {
        WaveSnapshot(history: history, energy: energy, phase: phase, frame: frame, demo: synthetic)
    }
}

// MARK: - Snapshot (Sendable, read inside Canvas)

struct WaveSnapshot: Sendable {
    let history: [CGFloat]
    let energy: CGFloat
    let phase: CGFloat
    let frame: Int
    var demo = false

    /// Last `count` samples, oldest to newest.
    func tail(_ count: Int) -> [CGFloat] { Array(history.suffix(count)) }

    /// Shaped pseudo-band for spectrum styles (radial, dot matrix).
    func band(_ i: Int, _ n: Int, _ amp: CGFloat) -> CGFloat {
        let shape = sin(CGFloat(i) / CGFloat(n) * .pi)
        let wob = 0.5 + 0.5 * sin(CGFloat(i) * 0.9 + phase * 6 + sin(CGFloat(i)) * 2)
        return min(1, amp * (0.35 + shape * 0.9) * wob)
    }
}

// MARK: - Reactive waveform view

struct ReactiveWaveform: View {
    var style: WaveformStyle = .oscilloscope
    var audioLevel: Float = 0
    var color: Color
    var height: CGFloat = 26
    var synthetic = false
    /// When true the view scales past its own bounds as loudness rises, so it
    /// bursts out of the container. The ancestor must not clip and must have room.
    var overflow = false
    var overflowGain: CGFloat = 0.9

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var still = false
    @StateObject private var engine = WaveformEngine()

    var body: some View {
        let paused = still || reduceMotion
        let snap = paused ? WaveSnapshot.preview : engine.snapshot()
        let scale = overflow && !paused ? 1 + min(1.0, snap.energy) * overflowGain : 1
        Canvas { ctx, size in
            WaveformRenderer.draw(style: style, ctx: &ctx, size: size, snap: snap, accent: color)
        }
        .frame(height: height)
        .scaleEffect(x: 1, y: scale, anchor: .center)
        .onAppear {
            engine.synthetic = synthetic
            engine.target = CGFloat(audioLevel)
            if !paused { engine.start() }
        }
        .onChange(of: paused) { _, value in value ? engine.stop() : engine.start() }
        .onChange(of: synthetic) { _, value in engine.synthetic = value }
        .onDisappear { engine.stop() }
        .onChange(of: audioLevel) { _, v in engine.target = CGFloat(max(0, min(1, v))) }
        .accessibilityHidden(true)
    }
}

extension WaveSnapshot {
    static let preview = WaveSnapshot(
        history: (0..<100).map { 0.4 + 0.3 * sin(CGFloat($0) * 0.76) },
        energy: 0.78, phase: 0.8, frame: 0, demo: true)
}

// MARK: - Renderer (Canvas)

enum WaveformRenderer {
    static func draw(
        style: WaveformStyle, ctx: inout GraphicsContext, size: CGSize,
        snap: WaveSnapshot, accent: Color
    ) {
        let w = size.width
        let h = size.height
        let amp = snap.energy
        switch style {
        case .silk: silk(&ctx, w, h, snap, accent)
        case .oscilloscope: oscilloscope(&ctx, w, h, snap, accent)
        case .siri: siri(&ctx, w, h, snap, amp, accent)
        case .ribbon: ribbon(&ctx, w, h, snap, amp, accent)
        case .orb: orb(&ctx, w, h, snap, amp, accent)
        case .radial: radial(&ctx, w, h, snap, amp, accent)
        case .particles: particles(&ctx, w, h, snap, amp, accent)
        case .dotMatrix: dotMatrix(&ctx, w, h, snap, amp, accent)
        case .glowPill: glowPill(&ctx, w, h, amp, accent)
        case .ink: ink(&ctx, w, h, snap, accent)
        }
    }

    private static func glow(_ ctx: GraphicsContext, _ color: Color, _ radius: CGFloat) -> GraphicsContext {
        guard radius > 0.4 else { return ctx }
        var g = ctx
        g.addFilter(.shadow(color: color, radius: radius, x: 0, y: 0))
        return g
    }

    private static func capsulePath(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
        Path(
            roundedRect: CGRect(x: x, y: y, width: w, height: h),
            cornerRadius: min(w, h) / 2, style: .continuous)
    }

    // 1. Scrolling oscilloscope
    private static func oscilloscope(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ accent: Color
    ) {
        let n = min(90, max(10, Int(w / 5)))
        let bars = snap.tail(n)
        let gap: CGFloat = min(3, w / CGFloat(n) * 0.45)
        let bw = max(2, (w - gap * CGFloat(n - 1)) / CGFloat(n))
        let mid = CGFloat(n - 1) / 2
        let cy = h / 2
        for (i, s) in bars.enumerated() {
            let dist = abs(CGFloat(i) - mid) / mid
            let env = 1 - pow(dist, 1.7) * 0.65
            let a = s * env
            let bh = max(bw, a * h * 0.92)
            let x = CGFloat(i) * (bw + gap)
            let g = glow(ctx, accent.opacity(min(0.8, a * 1.4)), a * 12)
            g.fill(capsulePath(x, cy - bh / 2, bw, bh), with: .color(accent.opacity(0.4 + min(0.6, a))))
        }
    }

    // 2. Siri equalizer
    private static func siri(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ amp: CGFloat, _ accent: Color
    ) {
        let n = max(10, min(100, Int(w / 6)))
        let gap: CGFloat = min(4, w / CGFloat(n) * 0.29)
        let bw = (w * 0.7 - gap * CGFloat(n - 1)) / CGFloat(n)
        let x0 = (w - (bw + gap) * CGFloat(n) + gap) / 2
        let cy = h / 2
        for i in 0..<n {
            let center = 1 - abs(CGFloat(i) - CGFloat(n - 1) / 2) / CGFloat(n) * 0.6
            let v = amp * (0.4 + 0.6 * abs(sin(CGFloat(i) * 1.3 + snap.phase * 7))) * center
            let bh = max(bw, v * h * 0.8)
            let rect = CGRect(x: x0 + CGFloat(i) * (bw + gap), y: cy - bh / 2, width: bw, height: bh)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [accent.opacity(0.95), accent.opacity(0.5)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY))
            let g = glow(ctx, accent.opacity(0.5), v * 9)
            g.fill(Path(roundedRect: rect, cornerRadius: bw / 2, style: .continuous), with: shading)
        }
    }

    // 3. Fluid ribbon
    private static func ribbon(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ amp: CGFloat, _ accent: Color
    ) {
        let cy = h / 2
        let pts = 90
        let ph = snap.phase
        func path() -> Path {
            var p = Path()
            for i in 0...pts {
                let k = CGFloat(i) / CGFloat(pts)
                let x = k * w
                let env = sin(k * .pi)
                let y =
                    cy + sin(k * 10 - ph * 6) * amp * h * 0.42 * env
                    + sin(k * 23 + ph * 9) * amp * h * 0.16 * env
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            return p
        }
        let pth = path()
        ctx.stroke(pth, with: .color(accent.opacity(0.18)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        let g = glow(ctx, accent.opacity(0.6), 8)
        g.stroke(
            pth, with: .color(accent.opacity(0.95)),
            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
    }

    // 4. Liquid orb
    private static func orb(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ amp: CGFloat, _ accent: Color
    ) {
        let cx = w / 2
        let cy = h / 2
        let r = min(w, h) * 0.34
        let pts = 64
        let ph = snap.phase
        var p = Path()
        for i in 0...pts {
            let a = CGFloat(i) / CGFloat(pts) * .pi * 2
            let wob =
                1 + amp * 0.5 * sin(a * 3 + ph * 4) + amp * 0.28 * sin(a * 5 - ph * 6) + 0.05 * sin(a * 2 + ph * 2)
            let rr = r * wob
            let pt = CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        let shading = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [accent.opacity(0.9), accent.opacity(0.35), accent.opacity(0)]),
            center: CGPoint(x: cx, y: cy), startRadius: r * 0.2, endRadius: r * 2.1)
        let g = glow(ctx, accent.opacity(0.7), amp * 20)
        g.fill(p, with: shading)
        ctx.stroke(p, with: .color(accent.opacity(0.7)), lineWidth: 1.4)
    }

    // 5. Radial burst
    private static func radial(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ amp: CGFloat, _ accent: Color
    ) {
        let cx = w / 2
        let cy = h / 2
        let n = 44
        let r = min(w, h) * 0.16
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * .pi * 2
            let b = snap.band(i, n, amp)
            let len = r * 0.5 + b * min(w, h) * 0.32
            var p = Path()
            p.move(to: CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
            p.addLine(to: CGPoint(x: cx + cos(a) * (r + len), y: cy + sin(a) * (r + len)))
            ctx.stroke(
                p, with: .color(accent.opacity(0.5 + min(0.5, b))), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }
        let core = Path(ellipseIn: CGRect(x: cx - r * 0.72, y: cy - r * 0.72, width: r * 1.44, height: r * 1.44))
        let g = glow(ctx, accent.opacity(0.8), amp * 18)
        g.fill(core, with: .color(accent.opacity(0.15 + amp * 0.4)))
    }

    // 6. Particle field (deterministic)
    private static func particles(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ amp: CGFloat, _ accent: Color
    ) {
        let n = 54
        let cx = w / 2
        let cy = h / 2
        let maxR = min(w, h) * 0.42
        let ph = snap.phase
        for i in 0..<n {
            let seed = CGFloat((i * 928371) % 1000) / 1000
            let s = 0.3 + seed
            let a = seed * 6.28 + ph * (0.25 + amp * 1.2) * s
            let rr = (0.2 + seed * 0.5 + amp * 0.5 * s) * maxR
            let x = cx + cos(a) * rr
            let y = cy + sin(a) * rr * 0.7
            let size = 1.2 + amp * 2.6 * s
            let g = glow(ctx, accent.opacity(0.7), amp * 7)
            g.fill(
                Path(ellipseIn: CGRect(x: x - size, y: y - size, width: size * 2, height: size * 2)),
                with: .color(accent.opacity(0.35 + amp * 0.5)))
        }
    }

    // 7. Dot matrix
    private static func dotMatrix(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ amp: CGFloat, _ accent: Color
    ) {
        let cols = 24
        let rows = 6
        let mx = w * 0.06
        let my = h * 0.16
        let gw = (w - mx * 2) / CGFloat(cols)
        let gh = (h - my * 2) / CGFloat(rows)
        let dot = min(gw, gh) * 0.32
        for c in 0..<cols {
            let level = snap.band(c, cols, amp) * CGFloat(rows)
            for r in 0..<rows {
                let on = CGFloat(rows - 1 - r) < level
                let x = mx + gw * CGFloat(c) + gw / 2
                let y = my + gh * CGFloat(r) + gh / 2
                let rect = CGRect(x: x - dot, y: y - dot, width: dot * 2, height: dot * 2)
                if on {
                    let g = glow(ctx, accent.opacity(0.7), 6)
                    g.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.9)))
                } else {
                    ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.06)))
                }
            }
        }
    }

    // 8. Glow pill
    private static func glowPill(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ amp: CGFloat, _ accent: Color
    ) {
        let cx = w / 2
        let cy = h / 2
        let pw = w * 0.5 * (1 + amp * 0.12)
        let ph = h * 0.32 * (1 + amp * 0.5)
        for g in stride(from: 2, through: 0, by: -1) {
            let gg = CGFloat(g)
            let gw = pw + gg * amp * 26
            let gh = ph + gg * amp * 20
            let op = g == 0 ? 0.95 : (0.12 / gg) * (0.4 + amp)
            let gctx = glow(ctx, accent.opacity(0.6), g == 0 ? 0 : amp * 26)
            gctx.fill(capsulePath(cx - gw / 2, cy - gh / 2, gw, gh), with: .color(accent.opacity(op)))
        }
        let sheen = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [.white.opacity(0.5), .white.opacity(0)]),
            startPoint: CGPoint(x: cx, y: cy - ph / 2), endPoint: CGPoint(x: cx, y: cy + ph / 2))
        ctx.fill(capsulePath(cx - pw / 2, cy - ph / 2, pw, ph), with: sheen)
    }

    // 9. Ink wave
    private static func ink(
        _ ctx: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ accent: Color
    ) {
        let n = 70
        let buf = snap.tail(n)
        let cy = h / 2
        var p = Path()
        p.move(to: CGPoint(x: 0, y: cy))
        for (i, s) in buf.enumerated() {
            let x = CGFloat(i) / CGFloat(n - 1) * w
            p.addLine(to: CGPoint(x: x, y: cy - s * h * 0.46))
        }
        for i in stride(from: buf.count - 1, through: 0, by: -1) {
            let x = CGFloat(i) / CGFloat(n - 1) * w
            p.addLine(to: CGPoint(x: x, y: cy + buf[i] * h * 0.46))
        }
        p.closeSubpath()
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [accent.opacity(0.15), accent.opacity(0.85), accent.opacity(0.15)]),
            startPoint: CGPoint(x: w / 2, y: 0), endPoint: CGPoint(x: w / 2, y: h))
        let g = glow(ctx, accent.opacity(0.5), snap.energy * 14)
        g.fill(p, with: shading)
    }
}

extension WaveformRenderer {
    // Precompute each section of the ribbon once and share it across the filaments.
    private struct Section {
        let x, a, b, c, twist, offset, pulse: CGFloat
    }
    static func silk(
        _ context: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat,
        _ snap: WaveSnapshot, _ accent: Color
    ) {
        guard w > 1, h > 1 else { return }
        let wide = w > 330
        let count = wide ? 230 : 64
        let layers = wide ? 40 : 16
        let t = snap.phase * (snap.demo ? 0.42 : 1.45)
        let volume = snap.demo ? 0.94 + 0.045 * sin(0.86 * t) : 0.16 + snap.energy
        let drift = 0.009 * sin(t * 0.73)
        var field = [Section]()
        field.reserveCapacity(count + 1)
        for i in 0...count {
            let x = CGFloat(i) / CGFloat(count)
            let s = pow(max(0, sin(x * .pi)), 0.54)
            let off = x + drift + 0.012 * sin(t * 1.4 + 10 * x)
            func g(_ center: CGFloat, _ width: CGFloat) -> CGFloat {
                let delta = (off - center) / width
                return exp(-delta * delta)
            }
            let a =
                -0.23 * g(0.147, 0.054) + 0.275 * g(0.265, 0.062) - 0.87 * g(0.404, 0.058)
                + 0.665 * g(0.532, 0.049) - 0.483 * g(0.666, 0.069) + 0.25 * g(0.822, 0.065)
            let b =
                0.13 * g(0.20, 0.05) - 0.41 * g(0.32, 0.058) + 0.58 * g(0.442, 0.065)
                - 0.76 * g(0.57, 0.059) + 0.33 * g(0.722, 0.058) - 0.152 * g(0.85, 0.04)
            let c = s * (0.22 * sin(x * 24 + t * 0.7) + 0.2 * cos(x * 13 - t * 0.29) + 0.08 * sin(x * 46 + t * 0.74))
            let pulse = snap.demo ? 0 : 0.16 * sin(t * 5 + x * 34) * s * snap.energy
            field.append(
                Section(
                    x: x * w, a: a, b: b, c: c, twist: s * sin(22 * x - 1.7 * t), offset: s * cos(12 * x + t),
                    pulse: pulse))
        }
        let highlight = accent == Color(hex: "#FF5127") ? Color(hex: "#FF9043") : accent
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [accent.opacity(0.22), accent, highlight, accent, highlight, accent, accent.opacity(0.22)]
            ),
            startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
        var ctx = context
        ctx.blendMode = .plusLighter
        let scale = h * 0.522 * volume
        for layer in 0..<(layers + 10) {
            let inner = layer >= layers
            let f = inner ? CGFloat(layer - layers) / 9 : CGFloat(layer) / CGFloat(layers - 1)
            let edge = layer == 0 || layer == layers - 1
            let twist = sin(f * .pi)
            let ripple = 0.04 * cos(f * 2 * .pi)
            var path = Path()
            for section in field {
                let y: CGFloat
                if inner {
                    y =
                        section.c * (1 - f) * 0.9 + 0.4 * section.a * f + 0.16 * twist * section.twist + 0.08
                        * section.offset
                } else {
                    y =
                        section.a * (1 - f) + section.b * f + twist * (section.c + 0.23 * section.offset) + ripple
                        * section.twist
                }
                let point = CGPoint(x: section.x, y: h / 2 + scale * (y + section.pulse))
                if section.x == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            ctx.opacity = edge ? 0.86 : inner ? 0.16 : 0.26 + 0.25 * pow(abs(Double(f) - 0.5) * 2, 4)
            ctx.stroke(path, with: edge ? .color(highlight) : shading, lineWidth: edge ? 1.2 : 0.72)
            if edge || layer % 4 == 0 {
                ctx.opacity = edge ? 0.068 : 0.026
                ctx.stroke(path, with: shading, lineWidth: wide ? 9 : 3)
            }
        }
        if wide {
            for i in 0..<245 {
                let d = field[(i * 71) % count]
                let offset = sin(CGFloat(i) * 82.14) * 0.6
                ctx.opacity = 0.17 + 0.14 * cos(Double(t) + Double(i))
                ctx.fill(
                    Path(
                        ellipseIn: CGRect(
                            x: d.x, y: h / 2 + scale * ((d.a + d.b) * 0.54 + offset),
                            width: 1.3, height: 1.3)), with: .color(highlight))
            }
        }
    }
}
