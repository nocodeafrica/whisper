import Foundation
import SwiftData

@MainActor
@Observable
final class HistoryStore {
    // SwiftData mutations are observed by every surface, including the two panels.
    private(set) var revision = 0
    private(set) var saveFailed = false
    // SwiftUI can still request a fetch as its last window is being dismantled.
    // Keep the container alive for as long as any view can reach this store.
    private let container: ModelContainer
    private let context: ModelContext

    init(context: ModelContext) {
        self.container = context.container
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

    /// The journal ID makes finalization idempotent if the app is killed after
    /// SwiftData commits but before the temporary audio has been removed.
    func containsRecording(_ id: UUID) throws -> Bool {
        let predicate = #Predicate<TranscriptionRecord> { $0.id == id }
        return try context.fetchCount(FetchDescriptor(predicate: predicate)) > 0
    }

    func saveRecording(_ draft: TranscriptDraft, text: String, enhanced: Bool, source: String) throws {
        guard draft.missing == 0, !text.isEmpty else { throw RecordingFailure.gaps }
        if try containsRecording(draft.id) { return }
        let record = TranscriptionRecord(
            text: text, date: draft.date,
            duration: Double(draft.cursor) / Double(SpeechWindow.rate), wasEnhanced: enhanced, appName: source)
        record.id = draft.id
        context.insert(record)
        do {
            try context.save()
            saveFailed = false
            revision &+= 1
        } catch {
            context.delete(record)
            saveFailed = true
            throw RecordingFailure.history
        }
    }

    func fetchAll() -> [TranscriptionRecord] {
        _ = revision
        let all = (try? context.fetch(FetchDescriptor<TranscriptionRecord>())) ?? []
        return HistoryStore.sortedPinnedThenNewest(all)
    }

    func fetchRecent(limit: Int) -> [TranscriptionRecord] {
        guard limit > 0 else { return [] }
        _ = revision
        var request = FetchDescriptor<TranscriptionRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        request.fetchLimit = limit
        return (try? context.fetch(request)) ?? []
    }

    func sinceLastWeek(now: Date) -> [TranscriptionRecord] {
        _ = revision
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) else { return [] }
        let predicate = #Predicate<TranscriptionRecord> { $0.date >= start }
        return (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []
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
        do { try context.delete(model: TranscriptionRecord.self) } catch {
            saveFailed = true
            return
        }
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
            saveFailed = false
            revision &+= 1
        } catch {
            saveFailed = true
            NSLog("[FlowVoice] HistoryStore save failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Pure ordering helpers (unit-testable without a ModelContainer)

    /// Pinned first, then newest first.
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
