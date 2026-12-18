import Foundation
import WhisperKit

final class TranscriptionEngine: SpeechDecoder {
    private let regional = RegionalDecoder()
    private var whisperKit: WhisperKit?
    private var currentModelName: String?

    var isLoaded: Bool {
        whisperKit != nil
    }

    static func localFolder(for model: WhisperModel) -> URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = documents.appending(
            path: "huggingface/models/argmaxinc/whisperkit-coreml/openai_whisper-\(model.rawValue)")
        let parts = ["AudioEncoder.mlmodelc", "MelSpectrogram.mlmodelc", "TextDecoder.mlmodelc", "config.json"]
        return parts.allSatisfy { FileManager.default.fileExists(atPath: directory.appending(path: $0).path) }
            ? directory : nil
    }

    func loadModel(_ model: WhisperModel) async throws {
        let modelName = model.rawValue

        // Skip if already loaded
        if currentModelName == modelName && whisperKit != nil {
            NSLog("[FlowVoice] Model \(modelName) already loaded, skipping")
            return
        }

        whisperKit = nil
        currentModelName = nil

        NSLog("[FlowVoice] Starting WhisperKit init for model: \(modelName)...")
        let config = WhisperKitConfig(
            model: modelName,
            modelFolder: Self.localFolder(for: model)?.path,
            verbose: false,
            prewarm: true,
            load: true
        )
        NSLog("[FlowVoice] WhisperKit config created, calling WhisperKit(config)...")
        whisperKit = try await WhisperKit(config)
        NSLog("[FlowVoice] WhisperKit init completed for model: \(modelName)")
        currentModelName = modelName
    }

    func transcribe(audioSamples: [Float], language: String = "en") async throws -> String {
        guard isLoaded || SpeechPack.pack(language) != nil else { throw TranscriptionError.modelNotLoaded }

        guard !audioSamples.isEmpty else {
            return ""
        }

        return try await recognize(SpeechWindow(audioSamples, continuous: false), language: language).text
    }

    func recognize(_ window: SpeechWindow, language: String) async throws -> SpeechWindow.Decoded {
        if let pack = SpeechPack.pack(language) { return try await regional.recognize(window, pack:pack) }
        guard let whisperKit else { throw TranscriptionError.modelNotLoaded }
        let options = DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: language == "auto" ? nil : language,
            temperatureFallbackCount: 3,
            sampleLength: 224,
            usePrefillPrompt: true,
            detectLanguage: language == "auto",
            skipSpecialTokens: true,
            wordTimestamps: window.continuous && whisperKit.textDecoder.supportsWordTimestamps,
            noSpeechThreshold: 0.6
        )

        var audio = window.samples
        // WhisperKit otherwise skips input shorter than its one-second seek margin.
        if !audio.isEmpty && audio.count <= SpeechWindow.rate {
            audio.append(contentsOf: repeatElement(0, count: SpeechWindow.rate * 5 / 4 - audio.count))
        }
        let results: [TranscriptionResult] = try await whisperKit.transcribe(
            audioArray: audio,
            decodeOptions: options
        )

        let text =
            results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return window.aligned(text: text, words: results.flatMap(\.segments).flatMap { $0.words ?? [] })
    }

    /// Download a model without keeping it active (for pre-downloading)
    func downloadOnly(_ model: WhisperModel) async throws {
        let modelName = model.rawValue
        NSLog("[FlowVoice] TranscriptionEngine: Download-only for \(modelName)...")
        let config = WhisperKitConfig(
            model: modelName,
            verbose: true,
            prewarm: false
        )
        // Initialize to trigger download, then discard
        _ = try await WhisperKit(config)
        NSLog("[FlowVoice] TranscriptionEngine: Download-only completed for \(modelName)")
    }

    func unloadModel() {
        whisperKit = nil
        currentModelName = nil
    }
}

enum TranscriptionError: LocalizedError {
    case modelNotLoaded
    case transcriptionFailed(String)

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded:
            return "No Whisper model is loaded. Please select and download a model in Settings."
        case .transcriptionFailed(let reason):
            return "Transcription failed: \(reason)"
        }
    }
}
