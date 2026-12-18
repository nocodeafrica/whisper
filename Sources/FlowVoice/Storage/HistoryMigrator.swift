import Foundation

@MainActor
enum HistoryMigrator {
    nonisolated static let legacyKey = "FlowVoice_TranscriptionHistory"

    struct LegacyRecord: Codable {
        let id: UUID
        let text: String
        let date: Date
        let duration: TimeInterval
        let wasEnhanced: Bool
        let status: String
    }

    /// Pure decode of the legacy UserDefaults blob. Returns nil on corrupt data.
    /// Unit-testable without a ModelContainer.
    nonisolated static func decodeLegacy(_ data: Data) -> [LegacyRecord]? {
        do {
            return try JSONDecoder().decode([LegacyRecord].self, from: data)
        } catch {
            NSLog("[FlowVoice] History migration decode failed, leaving legacy data intact: \(error.localizedDescription)")
            return nil
        }
    }

    static func migrateIfNeeded(store: HistoryStore, defaults: UserDefaults = .standard) {
        guard store.totalCount() == 0 else { return }
        guard let data = defaults.data(forKey: legacyKey) else { return }
        guard let legacy = decodeLegacy(data) else { return }

        for item in legacy {
            let status = TranscriptionStatus(rawValue: item.status) ?? .success
            store.add(
                text: item.text,
                duration: item.duration,
                wasEnhanced: item.wasEnhanced,
                status: status,
                appName: nil
            )
        }
        if !store.saveFailed { defaults.removeObject(forKey: legacyKey) }
    }
}
