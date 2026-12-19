import CoreML
import Foundation

/// Greedy TDT inference for the pinned Fluid Speech Mini Core ML export.
/// Core ML objects stay on TranscriptionEngine's actor, including the cached recurrent state.
final class FluidSpeechMini {
    static let capacity = 15 * SpeechWindow.rate
    private static let blank = 8192
    private static let channels = 1024
    private let preprocessor, encoder, decoder, joint: MLModel
    private let vocabulary: [String]

    init(directory: URL) throws {
        func open(_ name: String, _ units: MLComputeUnits = .cpuOnly) throws -> MLModel {
            let path = directory.appending(path: name + ".mlmodelc")
            guard FileManager.default.fileExists(atPath: path.path) else { throw SpeechFailure.missingAssets }
            let config = MLModelConfiguration()
            config.computeUnits = units
            return try MLModel(contentsOf: path, configuration: config)
        }

        let url = directory.appending(path: "parakeet_v3_vocab.json")
        guard let data = try? Data(contentsOf: url),
            let pieces = try? JSONDecoder().decode([String: String].self, from: data),
            pieces.count == Self.blank
        else { throw SpeechFailure.missingAssets }
        vocabulary = try (0..<Self.blank).map { index in
            guard let piece = pieces[String(index)] else { throw SpeechFailure.missingAssets }
            return piece
        }
        preprocessor = try open("Preprocessor")
        encoder = try open("Encoder", .cpuAndNeuralEngine)
        decoder = try open("Decoder")
        joint = try open("JointDecision")
    }

    private func zeros(_ shape: [NSNumber], _ type: MLMultiArrayDataType = .float32) throws -> MLMultiArray {
        let data = try MLMultiArray(shape: shape, dataType: type)
        // Both float32 and int32 buffers here need four bytes per element.
        memset(data.dataPointer, 0, MemoryLayout<Float>.stride * data.count)
        return data
    }

    private func predict(_ model: MLModel, _ features: [String: MLMultiArray]) throws -> MLFeatureProvider {
        try model.prediction(from: MLDictionaryFeatureProvider(dictionary: features))
    }

    func decode(_ window: SpeechWindow) throws -> SpeechWindow.Decoded {
        let samples = window.samples
        guard !samples.isEmpty, samples.count <= Self.capacity else { throw SpeechFailure.invalidOutput }
        let input = try zeros([1, NSNumber(value: Self.capacity)])
        samples.withUnsafeBufferPointer { buffer in
            if let source = buffer.baseAddress {
                input.dataPointer.assumingMemoryBound(to: Float.self).update(from: source, count: buffer.count)
            }
        }
        let size = try zeros([1], .int32)
        size[0] = NSNumber(value: samples.count)
        let mel = try predict(preprocessor, ["audio_signal": input, "audio_length": size])
        let features = try predict(encoder, ["mel": try mel.array("mel"), "mel_length": try mel.array("mel_length")])
        let frames = try features.array("encoder")
        let length = try features.array("encoder_length")[0].intValue
        guard frames.shape.count == 3, frames.shape[0] == 1, frames.shape[1].intValue == Self.channels,
            length > 0, length <= frames.shape[2].intValue, length <= 188, frames.dataType == .float32
        else { throw SpeechFailure.invalidOutput }

        let column = try zeros([1, 1024, 1])
        let target = try zeros([1, 1], .int32)
        let one = try zeros([1], .int32)
        one[0] = 1
        var hidden = try zeros([2, 1, 640])
        var cell = try zeros([2, 1, 640])
        var prediction: MLFeatureProvider?
        var previous = Self.blank
        var time = 0
        var stalled = 0
        var words = FluidWords()
        while time < length {
            try Task.checkCancellation()
            if prediction == nil {
                target[0] = NSNumber(value: previous)
                prediction = try predict(
                    decoder, ["targets": target, "target_length": one, "h_in": hidden, "c_in": cell])
            }
            guard let state = prediction else { throw SpeechFailure.invalidOutput }
            let src = frames.dataPointer.assumingMemoryBound(to: Float.self)
            let dst = column.dataPointer.assumingMemoryBound(to: Float.self)
            let stride = frames.strides[1].intValue
            let offset = time * frames.strides[2].intValue
            for i in 0..<Self.channels { dst[i] = src[i * stride + offset] }
            let result = try predict(joint, ["encoder_step": column, "decoder_step": try state.array("decoder")])
            let token = try result.array("token_id")[0].intValue
            var duration = try result.array("duration")[0].intValue
            guard (0...Self.blank).contains(token), (0...4).contains(duration) else {
                throw SpeechFailure.invalidOutput
            }
            if token != Self.blank {
                words.append(vocabulary[token], frame: time)
                previous = token
                hidden = try state.array("h_out")
                cell = try state.array("c_out")
                prediction = nil
            }
            // A blank consumes audio but does not advance the text decoder state.
            stalled = duration == 0 ? stalled + 1 : 0
            if token == Self.blank || stalled >= 10 { duration = max(1, duration) }
            if duration > 0 { stalled = 0 }
            time += duration
        }
        return window.aligned(text: words.text, words: window.continuous ? words.timings : [])
    }
}

private extension MLFeatureProvider {
    func array(_ name: String) throws -> MLMultiArray {
        guard let value = featureValue(for: name)?.multiArrayValue, value.count > 0 else {
            throw SpeechFailure.invalidOutput
        }
        return value
    }
}

/// An encoder step represents 80 ms. Use word starts from the actual token alignment to
/// keep a little context at a forced live cut. Do not split a word into its subword pieces.
struct FluidWords {
    private var pieces: [(text: String, frame: Int)] = []
    private var newWord = true

    mutating func append(_ token: String, frame: Int) {
        guard !(token.hasPrefix("<") && token.hasSuffix(">")) else { return }
        for character in token {
            if character == "▁" || character.isWhitespace {
                newWord = true
            } else if newWord || pieces.isEmpty {
                pieces.append((String(character), frame))
                newWord = false
            } else {
                pieces[pieces.count - 1].text.append(character)
            }
        }
    }

    var text: String { pieces.map(\.text).joined(separator: " ") }

    var timings: [SpeechWindow.WordTiming] {
        pieces.indices.map { i in
            let next = i + 1 < pieces.count ? pieces[i + 1].frame : pieces[i].frame + 1
            // Start the next decode one frame early where possible. Equal timestamps
            // keep multiple words emitted on one frame together.
            let cut = max(pieces[i].frame, next - 1)
            return SpeechWindow.WordTiming(word: " " + pieces[i].text, end: Float(cut) * 0.08)
        }
    }
}
