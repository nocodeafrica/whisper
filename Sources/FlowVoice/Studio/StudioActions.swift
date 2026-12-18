import AppKit
import Foundation

extension AppDelegate {
    func focusedField(_ target: NSRunningApplication) -> AXUIElement? {
        let element = AXUIElementCreateApplication(target.processIdentifier)
        var value: CFTypeRef?
        guard target.isActive,
            AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    func makeRequest(record: TranscriptionRecord, plan: SessionPlan, live: MeetingNotes? = nil) -> DraftRequest {
        let studio = appState.studio
        var notes = record.frames.map(\.caption).joined(separator: "\n")
        if plan.purpose == .meeting, let live {
            notes = live.report
            if !live.goal.trimmed.isEmpty && !live.goalMentioned { notes += "\nCheck before closing • " + live.goal }
        }
        return DraftRequest(
            plan: plan, text: record.sourceText,
            context: studio.context(plan.project, for: record.sourceText), evidence: notes)
    }

    func generate(
        _ record: TranscriptionRecord, request: DraftRequest, translate: Bool, compose: Bool,
        writer: TextWriting? = nil
    ) async {
        let studio = appState.studio
        let id = record.id
        let language = Flow.languageName(record.spokenLanguage ?? "auto")
        guard let store = appState.historyStore, studio.processing.insert(id).inserted else { return }
        defer { studio.processing.remove(id) }
        studio.failures.removeValue(forKey: id)
        if compose
            && (record.studioOutput == nil || (!studio.activeWriter && writer == nil && record.outlineOnly == true))
        {
            try? store.saveResult(request.outline, for: id, english: false, outline: true)
        }
        guard studio.activeWriter || writer != nil else {
            if translate {
                studio.failures[id] = "Original saved. Set up the local assistant in Settings, then retry English."
            }
            return
        }
        let engine = WritingEngine(writer: writer ?? studio.writer)
        do {
            if translate {
                let cached =
                    record.pendingEnglish.flatMap { try? JSONDecoder().decode(EnglishProgress.self, from: $0) }
                    ?? EnglishProgress()
                let remaining = cached.remaining(in: request.text)
                let tail = remaining.isEmpty ? "" : try await engine.english(remaining, language: language)
                let output = cached.appending(tail, to: request.text, at: 0).translated
                try Task.checkCancellation()
                try store.saveResult(output, for: id, english: true)
            }
            if compose {
                guard let saved = try store.recording(id) else { return }
                var evidence = request.evidence
                let text = saved.english ?? request.text
                if request.plan.purpose == .point, writer == nil {
                    for mark in saved.frames {
                        try Task.checkCancellation()
                        guard try store.containsRecording(id), studio.activeWriter else { return }
                        if let label = try? await studio.writer.describe(mark) {
                            evidence += "\nMark \(mark.number), possible target • " + label.prefixString(260)
                        }
                    }
                }
                let translated = DraftRequest(
                    plan: request.plan, text: text, context: request.context, evidence: evidence)
                let result = try await engine.draft(translated)
                try Task.checkCancellation()
                try store.saveResult(result, for: id, english: false)
            }
        } catch {
            if !Task.isCancelled, (try? store.containsRecording(id)) == true {
                studio.failures[id] = "Original saved. " + error.localizedDescription
                notify("Original saved. Retry the unfinished result in History.")
            }
        }
    }

    func memorySources(_ question: String) -> [TranscriptionRecord] {
        let studio = appState.studio
        guard studio.library.memory, !question.trimmed.isEmpty else { return [] }
        let terms = Set(
            question.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .filter {
                    $0.count > 2
                        && !["what", "this", "did", "how", "the", "and", "was", "when", "about", "have"].contains($0)
                })
        let id = studio.project.id
        let options = (appState.historyStore?.fetchAll() ?? []).filter { $0.plan?.project == id }
        let ranked = options.map { record -> (TranscriptionRecord, Int) in
            let tokens = (record.sourceText + " " + (record.english ?? "")).lowercased().split(whereSeparator: {
                !$0.isLetter && !$0.isNumber
            })
            return (record, Set(tokens).intersection(terms).count)
        }.sorted { a, b in a.1 == b.1 ? a.0.date > b.0.date : a.1 > b.1 }
        let relevant = ranked.filter { $0.1 > 0 }
        return (relevant.isEmpty && studio.activeWriter ? ranked : relevant).prefix(5).map { $0.0 }
    }

    func answer(_ question: String, sources: [TranscriptionRecord]) async throws -> String {
        let studio = appState.studio
        guard studio.library.memory && studio.activeWriter else { throw StudioError.needsLocalModel }
        let evidence = sources.enumerated().map { i, record in
            "[\(i+1)] \(record.date.formatted())\n" + (record.english ?? record.sourceText).prefixString(850)
        }.joined(separator: "\n\n")
        return try await studio.writer.complete(
            instruction:
                "Answer the question using only these project records. Newer approved decisions override older transcripts. Cite a recording by its [number] or cite the approved topic. If unsure, say so. Never invent an answer.",
            source: "Today \(Date().formatted())\nApproved notes\n" + studio.project.context(for: question)
                + "\nRecordings\n" + evidence + "\nQuestion\n" + question)
    }
}
