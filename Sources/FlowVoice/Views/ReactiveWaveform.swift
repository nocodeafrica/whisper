import SwiftUI

// MARK: - Waveform engine
//
// Drives a 60fps scrolling oscilloscope from a single RMS level. Each tick the
// latest level is spring-smoothed (fast attack, slow release) and pushed into a
// ring buffer, so the bars read as a live envelope of the actual voice rather
// than a canned sine wave. When quiet, a low-amplitude idle shimmer keeps it
// alive without looking noisy.

@MainActor
final class WaveformEngine: ObservableObject {
    @Published private(set) var bars: [CGFloat]
    @Published private(set) var energy: CGFloat = 0   // smoothed 0...1, for glow/color

    /// Latest raw level from the audio callback. Set externally; read each tick.
    var target: CGFloat = 0

    private let barCount: Int
    private var buffer: [CGFloat]
    private var writeIndex = 0
    private var smoothed: CGFloat = 0
    private var phase: CGFloat = 0
    private var timer: Timer?

    init(barCount: Int = 33) {
        self.barCount = barCount
        self.buffer = Array(repeating: 0, count: barCount)
        self.bars = Array(repeating: 0, count: barCount)
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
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
        buffer = Array(repeating: 0, count: barCount)
        bars = buffer
    }

    private func tick() {
        phase += 0.18

        // Spring smoothing: snap up fast, fall away slow. Feels punchy but not jittery.
        let attack: CGFloat = 0.55
        let release: CGFloat = 0.12
        let coeff = target > smoothed ? attack : release
        smoothed += (target - smoothed) * coeff
        energy += (smoothed - energy) * 0.2

        // Idle shimmer so a silent mic still breathes.
        let idle = (sin(phase * 0.9) * 0.5 + 0.5) * 0.06
        let value = max(smoothed, idle * (1 - smoothed))

        // Newest sample enters at the write head; bars scroll outward from center.
        buffer[writeIndex] = value
        writeIndex = (writeIndex + 1) % barCount

        // Present oldest..newest left to right for a scrolling-history read.
        var ordered = [CGFloat]()
        ordered.reserveCapacity(barCount)
        for i in 0..<barCount {
            ordered.append(buffer[(writeIndex + i) % barCount])
        }
        bars = ordered
    }
}

// MARK: - Reactive waveform view

struct ReactiveWaveform: View {
    var audioLevel: Float
    var color: Color
    var height: CGFloat = 26

    @StateObject private var engine = WaveformEngine()

    var body: some View {
        GeometryReader { geo in
            let count = engine.bars.count
            let gap: CGFloat = 3
            let barWidth = max(2, (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            let mid = CGFloat(count - 1) / 2

            HStack(alignment: .center, spacing: gap) {
                ForEach(Array(engine.bars.enumerated()), id: \.offset) { index, sample in
                    // Bell envelope: center bars carry more amplitude than the edges.
                    let dist = abs(CGFloat(index) - mid) / mid
                    let envelope = 1 - pow(dist, 1.7) * 0.7
                    let amp = sample * envelope
                    let barHeight = max(barWidth, amp * height)

                    Capsule(style: .continuous)
                        .fill(barColor(for: amp))
                        .frame(width: barWidth, height: barHeight)
                        .shadow(color: color.opacity(Double(min(0.7, amp * 1.4))),
                                radius: amp * 6, x: 0, y: 0)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            .animation(.easeOut(duration: 0.07), value: engine.bars)
        }
        .frame(height: height)
        .onAppear { engine.start() }
        .onDisappear { engine.stop() }
        .onChange(of: audioLevel) { _, newValue in
            engine.target = CGFloat(max(0, min(1, newValue)))
        }
    }

    // Brighter and more opaque as a bar gets louder. Louder voice reads as hotter.
    private func barColor(for amp: CGFloat) -> Color {
        let base = color.opacity(0.35 + Double(min(0.65, amp)))
        return base
    }
}
