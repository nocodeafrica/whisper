import WhisperKit
import Foundation

final class TranscriptionEngine {
    private var whisperKit: WhisperKit?
    private var currentModelName: String?

    var isLoaded: Bool {
        whisperKit != nil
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
            verbose: true,
            prewarm: true
        )
        NSLog("[FlowVoice] WhisperKit config created, calling WhisperKit(config)...")
        whisperKit = try await WhisperKit(config)
        NSLog("[FlowVoice] WhisperKit init completed for model: \(modelName)")
        currentModelName = modelName
    }

    func transcribe(audioSamples: [Float], language: String = "en") async throws -> String {
        guard let whisperKit else {
            throw TranscriptionError.modelNotLoaded
        }

        guard !audioSamples.isEmpty else {
            return ""
        }

        let options = DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: language,
            temperatureFallbackCount: 3,
            sampleLength: 224,
            usePrefillPrompt: true,
            skipSpecialTokens: true,
            noSpeechThreshold: 0.6
        )

        let results = try await whisperKit.transcribe(
            audioArray: audioSamples,
            decodeOptions: options
        )

        let text = results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return text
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
