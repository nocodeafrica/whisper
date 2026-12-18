import WhisperKit
import Foundation

@MainActor
@Observable
final class ModelManager {
    var downloadedModels: Set<String> = []
    var isDownloading: Bool = false
    var downloadProgress: Double = 0.0
    var currentDownloadModel: WhisperModel?

    private static let downloadedModelsKey = "FlowVoice_DownloadedModels"

    init() {
        loadDownloadedModels()
    }

    // MARK: - Persistence

    private func loadDownloadedModels() {
        if let saved = UserDefaults.standard.stringArray(forKey: Self.downloadedModelsKey) {
            downloadedModels = Set(saved)
        }
    }

    private func saveDownloadedModels() {
        UserDefaults.standard.set(Array(downloadedModels), forKey: Self.downloadedModelsKey)
    }

    func isModelDownloaded(_ model: WhisperModel) -> Bool {
        TranscriptionEngine.localFolder(for: model) != nil || downloadedModels.contains(model.rawValue)
    }

    func markModelDownloaded(_ model: WhisperModel) {
        downloadedModels.insert(model.rawValue)
        saveDownloadedModels()
    }

    // MARK: - Download

    func downloadModel(_ model: WhisperModel) async throws {
        isDownloading = true
        currentDownloadModel = model
        downloadProgress = 0.0

        defer {
            isDownloading = false
            currentDownloadModel = nil
        }

        NSLog("[FlowVoice] ModelManager: Starting download of \(model.rawValue)...")

        // WhisperKit handles model downloading internally when you initialize it
        // We create a temporary instance to trigger the download, running off main actor
        try await Task.detached {
            let config = WhisperKitConfig(
                model: model.rawValue,
                verbose: true,
                prewarm: true
            )
            _ = try await WhisperKit(config)
        }.value

        downloadProgress = 1.0
        markModelDownloaded(model)
        NSLog("[FlowVoice] ModelManager: Download completed for \(model.rawValue)")
    }

    func deleteModel(_ model: WhisperModel) {
        downloadedModels.remove(model.rawValue)
        saveDownloadedModels()
        NSLog("[FlowVoice] ModelManager: Removed \(model.rawValue) from downloaded list")
    }
}
