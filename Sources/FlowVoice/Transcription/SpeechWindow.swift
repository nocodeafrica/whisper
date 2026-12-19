import Foundation

/// Offsets throughout the live path are integer positions in one 16 kHz mono stream.
struct SpeechWindow {
    static let rate = 16_000
    static let earliest = 3 * rate
    static let limit = 7 * rate
    static let frame = rate / 50

    let samples: [Float]
    let continuous: Bool
    let quiet: Bool

    /// Prefer a pause. For uninterrupted speech use the final second as context
    /// and let the decoder’s word boundaries decide where the next window begins.
    static func next(_ audio: [Float], finishing: Bool) -> Self? {
        guard !audio.isEmpty else { return nil }
        if finishing && audio.count <= limit { return Self(audio, continuous: false) }
        guard audio.count >= earliest else { return nil }
        let count = min(audio.count, limit)
        var low = 0
        var peak: Float = 0
        for i in stride(from: 0, through: count - frame, by: frame) {
            let energy = power(audio[i..<(i + frame)])
            peak = max(peak, energy)
            if i >= earliest - frame * 5 && energy < max(0.000001, min(0.000025, peak * 0.003)) {
                low += 1
                if low >= 12 {
                    return Self(Array(audio.prefix(i - frame * 5)), continuous: false)
                }
            } else {
                low = 0
            }
        }
        guard count == limit else { return nil }
        return Self(Array(audio.prefix(limit)), continuous: true)
    }

    init(_ samples: [Float], continuous: Bool) {
        self.samples = samples
        self.continuous = continuous
        self.quiet = !stride(from: 0, to: samples.count, by: Self.frame).contains { i in
            Self.power(samples[i..<min(i + Self.frame, samples.count)]) > 0.00000025
        }
    }

    // A click can trip the silence test even when the last pause has no speech.
    // This only permits an extra context check, never automatic deletion of audio.
    var possibleTrailingNoise: Bool {
        guard !samples.isEmpty, samples.count <= Self.rate else { return false }
        var active = 0
        for i in stride(from: 0, to: samples.count, by: Self.frame) {
            let level = Self.power(samples[i..<min(i + Self.frame, samples.count)])
            if level > 0.0004 { return false }
            if level >= 0.000025 { active += 1 }
            if active > 1 { return false }
        }
        return true
    }

    private static func power(_ frame: ArraySlice<Float>) -> Float {
        frame.reduce(Float(0)) { $0 + $1 * $1 } / Float(frame.count)
    }

    struct WordTiming {
        let word: String
        let end: Float
    }

    struct Decoded {
        let text: String
        let consumed: Int
    }

    func aligned(text: String, words: [WordTiming]) -> Decoded {
        let all = Decoded(text: text.trimmingCharacters(in: .whitespacesAndNewlines), consumed: samples.count)
        guard continuous, words.count >= 2 else { return all }
        let last = Float(samples.count) / Float(Self.rate) - 0.8
        // Never guess a time from a token count. Keep the whole output if no safe boundary exists.
        guard
            let i = words.indices.dropLast().last(where: {
                words[$0].end.isFinite && words[$0].end >= 3 && words[$0].end <= last
                    && words[$0 + 1].end > words[$0].end
            })
        else { return all }
        let kept = words[...i].map(\.word).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kept.isEmpty else { return all }
        return Decoded(text: kept, consumed: Int((words[i].end * Float(Self.rate)).rounded()))
    }
}

protocol SpeechDecoder {
    func recognize(_ window: SpeechWindow, language: String) async throws -> SpeechWindow.Decoded
}
