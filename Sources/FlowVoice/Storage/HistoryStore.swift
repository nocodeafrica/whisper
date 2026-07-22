import Foundation
import SwiftData

@MainActor
final class HistoryStore {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    @discardableResult
    func add(
        text: String,
        duration: TimeInterval,
        wasEnhanced: Bool,
        status: TranscriptionStatus,
        appName: String?
    ) -> TranscriptionRecord {
        let record = TranscriptionRecord(
            text: text,
            duration: duration,
            wasEnhanced: wasEnhanced,
            status: status,
            appName: appName
        )
        context.insert(record)
        save()
        return record
    }

    func fetchAll() -> [TranscriptionRecord] {
        let all = (try? context.fetch(FetchDescriptor<TranscriptionRecord>())) ?? []
        return HistoryStore.sortedPinnedThenNewest(all)
    }

    func fetchRecent(limit: Int) -> [TranscriptionRecord] {
        let all = (try? context.fetch(FetchDescriptor<TranscriptionRecord>())) ?? []
        return HistoryStore.recentSlice(all, limit: limit)
    }

    func search(_ query: String) -> [TranscriptionRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fetchAll() }
        let predicate = #Predicate<TranscriptionRecord> { $0.text.localizedStandardContains(trimmed) }
        let matched = (try? context.fetch(FetchDescriptor<TranscriptionRecord>(predicate: predicate))) ?? []
        return HistoryStore.sortedPinnedThenNewest(matched)
    }

    func totalCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<TranscriptionRecord>())) ?? 0
    }

    func delete(_ record: TranscriptionRecord) {
        context.delete(record)
        save()
    }

    func clearAll() {
        try? context.delete(model: TranscriptionRecord.self)
        save()
    }

    func togglePin(_ record: TranscriptionRecord) {
        record.isPinned.toggle()
        save()
    }

    func updateText(_ record: TranscriptionRecord, to newText: String) {
        record.text = newText
        save()
    }

    private func save() {
        do {
            try context.save()
        } catch {
            NSLog("[FlowVoice] HistoryStore save failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Pure ordering helpers (unit-testable without a ModelContainer)

    /// Pinned first, then newest first. Sorted in Swift because SortDescriptor's
    /// keypath initializer requires an NSObject root, which @Model classes are not.
    nonisolated static func sortedPinnedThenNewest(_ records: [TranscriptionRecord]) -> [TranscriptionRecord] {
        records.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.date > rhs.date
        }
    }

    /// Newest first, capped at `limit`.
    nonisolated static func recentSlice(_ records: [TranscriptionRecord], limit: Int) -> [TranscriptionRecord] {
        Array(records.sorted { $0.date > $1.date }.prefix(limit))
    }
}
