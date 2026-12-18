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

    @discardableResult
    func saveRecording(
        _ draft: TranscriptDraft, text: String, enhanced: Bool, source: String, frames: [PointFrame] = [],
        progress: EnglishProgress? = nil
    ) throws -> TranscriptionRecord {
        guard draft.missing == 0, !text.isEmpty else { throw RecordingFailure.gaps }
        if let saved = try recording(draft.id) { return saved }
        let record = TranscriptionRecord(
            text: text, date: draft.date,
            duration: Double(draft.cursor) / Double(SpeechWindow.rate), wasEnhanced: enhanced, appName: source)
        record.id = draft.id
        record.original = draft.text
        record.spokenLanguage = draft.language
        if let progress, !progress.translated.isEmpty, draft.text.hasPrefix(progress.prefix) {
            record.pendingEnglish = try JSONEncoder().encode(progress)
        }
        record.studioPlan = try draft.plan.map { try JSONEncoder().encode($0) }
        if !frames.isEmpty { record.visualNotes = try JSONEncoder().encode(frames) }
        context.insert(record)
        do {
            try context.save()
            saveFailed = false
            revision &+= 1
            return record
        } catch {
            context.delete(record)
            saveFailed = true
            throw RecordingFailure.history
        }
    }

    func recording(_ id: UUID) throws -> TranscriptionRecord? {
        let predicate = #Predicate<TranscriptionRecord> { $0.id == id }
        return try context.fetch(FetchDescriptor<TranscriptionRecord>(predicate: predicate)).first
    }

    /// Derived output never replaces either the original or the user's edits.
    func saveResult(_ result: String, for id: UUID, english: Bool, outline: Bool = false) throws {
        guard let record = try recording(id), !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw RecordingFailure.history }
        if english {
            record.english = result
            record.pendingEnglish = nil
        } else {
            record.studioOutput = result
            record.outlineOnly = outline
            record.checkedSteps = nil
        }
        do {
            try context.save()
            saveFailed = false
            revision &+= 1
        } catch {
            context.rollback()
            saveFailed = true
            throw RecordingFailure.history
        }
    }

    func toggleStep(_ step: String, in record: TranscriptionRecord) {
        var steps = record.checkedSteps ?? []
        if steps.contains(step) { steps.removeAll { $0 == step } } else { steps.append(step) }
        record.checkedSteps = steps
        save()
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
        return fetchAll().filter { $0.matches(trimmed) }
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
        if record.original == nil { record.original = record.text }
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
