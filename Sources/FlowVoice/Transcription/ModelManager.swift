import WhisperKit
import Foundation

@MainActor
@Observable
final class ModelManager {
    var downloadedModels: Set<String> = []
    var isDownloading: Bool = false
    var downloadProgress: Double = 0.0
    var currentDownloadModel: WhisperModel?

    private let fileManager = FileManager.default

    var modelDirectory: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("FlowVoice/Models", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init() {
        refreshDownloadedModels()
    }

    func refreshDownloadedModels() {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: modelDirectory,
            includingPropertiesForKeys: nil
        ) else {
            downloadedModels = []
            return
        }

        downloadedModels = Set(
            contents
                .filter { $0.hasDirectoryPath }
                .map { $0.lastPathComponent }
        )
    }

    func isModelDownloaded(_ model: WhisperModel) -> Bool {
        // WhisperKit manages its own model downloads, so we check via its API
        // For simplicity, we track models we've successfully loaded before
        downloadedModels.contains(model.rawValue)
    }

    func downloadModel(_ model: WhisperModel) async throws {
        isDownloading = true
        currentDownloadModel = model
        downloadProgress = 0.0

        defer {
            isDownloading = false
            currentDownloadModel = nil
        }

        // WhisperKit handles model downloading internally when you initialize it
        // We create a temporary instance to trigger the download
        let config = WhisperKitConfig(
            model: model.rawValue,
            verbose: false,
            prewarm: false
        )
        _ = try await WhisperKit(config)

        downloadProgress = 1.0
        downloadedModels.insert(model.rawValue)
    }

    func deleteModel(_ model: WhisperModel) {
        let modelPath = modelDirectory.appendingPathComponent(model.rawValue)
        try? fileManager.removeItem(at: modelPath)
        downloadedModels.remove(model.rawValue)
    }
}
