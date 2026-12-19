import CoreML
import Foundation

/// Serializes Core ML predictions from live recording, recovery and voice commands.
/// Only one model lives in memory, and each window has independent decoder state.
actor TranscriptionEngine: SpeechDecoder {
    private let modelDirectory: URL?
    private var model: FluidSpeechMini?

    init(modelDirectory: URL? = nil) {
        self.modelDirectory = modelDirectory
    }

    func loadModel() throws {
        guard model == nil else { return }
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let directory = modelDirectory ?? bundle.url(forResource: "FluidSpeechMini", withExtension: nil) else {
            throw SpeechFailure.missingAssets
        }
        model = try FluidSpeechMini(directory: directory)
    }

    func recognize(_ window: SpeechWindow, language: String) throws -> SpeechWindow.Decoded {
        guard language == "en" || language == "auto" else { throw SpeechFailure.unsupportedLanguage }
        guard let model else { throw SpeechFailure.notReady }
        try Task.checkCancellation()
        if window.quiet { return .init(text: "", consumed: window.samples.count) }
        return try autoreleasepool { try model.decode(window) }
    }

    /// One-shot voice edits can outlast one Core ML input. Bound both memory and work per iteration.
    func transcribe(audioSamples: [Float], language: String = "en") throws -> String {
        var cursor = 0
        var parts = [String]()
        while cursor < audioSamples.count {
            let end = min(audioSamples.count, cursor + FluidSpeechMini.capacity)
            let window = SpeechWindow(Array(audioSamples[cursor..<end]), continuous: end < audioSamples.count)
            let result = try recognize(window, language: language)
            guard result.consumed > 0 else { throw SpeechFailure.invalidOutput }
            if !result.text.isEmpty { parts.append(result.text) }
            cursor += result.consumed
        }
        return parts.joined(separator: " ")
    }
}

enum SpeechFailure: LocalizedError {
    case missingAssets, notReady, invalidOutput, unsupportedLanguage

    var errorDescription: String? {
        switch self {
        case .missingAssets: "The built-in Fluid Speech Mini files are missing or damaged. Reinstall FlowVoice."
        case .notReady: "Fluid Speech Mini is still preparing."
        case .invalidOutput: "Fluid Speech Mini couldn't decode this section."
        case .unsupportedLanguage: "Fluid Speech Mini supports English dictation only."
        }
    }
}
