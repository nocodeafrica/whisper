import Foundation

/// Speculative English is a cache of a specific, immutable source prefix. If a
/// repaired gap changes that prefix, never splice it into the repaired transcript.
struct EnglishProgress: Codable, Equatable {
    var cursor = 0
    var prefix = ""
    var translated = ""
    func remaining(in source: String) -> String {
        guard !translated.isEmpty, source.hasPrefix(prefix) else { return source }
        return String(source.dropFirst(prefix.count)).trimmed
    }
    func appending(_ tail: String, to source: String, at end: Int) -> EnglishProgress {
        let earlier = source.hasPrefix(prefix) ? translated : ""
        let result = [earlier, tail].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return EnglishProgress(cursor: end, prefix: source, translated: result)
    }
}

extension RecordingJournal {
    func saveEnglish(_ state: EnglishProgress, id: UUID) throws {
        try JSONEncoder().encode(state).write(to: folder(id).appending(path: "english.json"), options: .atomic)
    }
    func english(_ draft: TranscriptDraft) -> EnglishProgress {
        guard draft.plan?.translate == true,
            let data = try? Data(contentsOf: folder(draft.id).appending(path: "english.json")),
            let cached = try? JSONDecoder().decode(EnglishProgress.self, from: data),
            cached.cursor <= draft.cursor, !cached.prefix.isEmpty, draft.text.hasPrefix(cached.prefix)
        else { return EnglishProgress() }
        return cached
    }
}

extension MeetingNotes {
    /// Only allow the model to label a real chunk. The displayed words come
    /// from the source, never from generated text.
    mutating func classify(_ response: String, in draft: TranscriptDraft, range: Range<Int>) {
        let kinds: [String: Category] = [
            "decision": .decision, "task": .commitment, "question": .question, "extra": .scope,
        ]
        for line in response.lowercased().split(separator: "\n") {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 2, let i = Int(fields[0]), range.contains(i), draft.parts.indices.contains(i),
                let kind = kinds[String(fields[1])], let phrase = draft.parts[i].text, !phrase.trimmed.isEmpty
            else { continue }
            let sample = i == 0 ? 0 : draft.parts[i - 1].end
            guard !items.contains(where: { $0.kind == kind && $0.sample == sample }) else { continue }
            items.append(Item(kind: kind, quote: phrase, sample: sample))
        }
    }
}

extension AppDelegate {
    // A single background job handles the latest committed range. It is never
    // on the audio callback or transcription queue, and skips past stale jobs.
    func advanceAssistant(_ draft: TranscriptDraft, journal: RecordingJournal) {
        let studio = appState.studio
        guard appState.isRecording, draft.missing == 0, let plan = draft.plan, studio.activeWriter,
            studio.liveTask == nil, draft.cursor >= studio.lastAnalysis + 12 * SpeechWindow.rate
        else { return }
        let translate = plan.translate && draft.language != "en"
        let meeting = plan.purpose == .meeting
        guard translate || meeting else { return }
        let old = studio.english
        let source = draft.text
        let range = studio.lastMeetingPart..<max(studio.lastMeetingPart, draft.parts.count)
        studio.lastAnalysis = draft.cursor
        studio.liveTask = Task {
            defer { if !Task.isCancelled { studio.liveTask = nil } }
            do {
                if translate {
                    let remaining = old.remaining(in: source)
                    if !remaining.isEmpty {
                        let english = try await WritingEngine(writer: studio.writer).english(
                            remaining, language: Flow.languageName(draft.language))
                        guard !Task.isCancelled, appState.liveDraft?.id == draft.id else { return }
                        let progress = old.appending(english, to: source, at: draft.cursor)
                        studio.english = progress
                        try? journal.saveEnglish(progress, id: draft.id)
                    }
                }
                if meeting && !range.isEmpty {
                    let lines = range.map { "\($0)  \(draft.phrase(at:$0))" }.joined(separator: "\n")
                    let output = try await studio.writer.complete(
                        instruction:
                            "Classify lines with decisions, tasks promised, questions or extra work. Return only matching lines as an integer line number, space and exactly one label from decision, task, question, extra. Example 3 task. Return NONE for no matches.",
                        source: lines.prefixString(6000))
                    guard !Task.isCancelled, appState.liveDraft?.id == draft.id else { return }
                    studio.live.classify(output, in: draft, range: range)
                    studio.lastMeetingPart = range.upperBound
                }
            } catch {
                // Local flags and source transcription continue. Finalization retries
                // any English that wasn't committed.
                if !Task.isCancelled { studio.liveWarning = true }
            }
        }
    }
}
