import Foundation

/// One consumer per session. It can lag behind capture without dropping samples,
/// and resumes from exactly the last committed sample after a restart.
struct LiveTranscriber {
    let journal: RecordingJournal
    let decoder: SpeechDecoder

    func run(
        _ draft: TranscriptDraft, live: RecordingAudio? = nil, recorded: Int = 0,
        progress: @escaping (TranscriptDraft, Int) async -> Void
    ) async throws -> TranscriptDraft {
        let file = try FileHandle(forReadingFrom: journal.audio(draft.id))
        defer { try? file.close() }
        var saved = draft
        var scanned = 0
        while true {
            try Task.checkCancellation()
            let state = live?.snapshot ?? RecordingAudio.Status(count: recorded, finished: true)
            if state.failed { throw RecordingFailure.storage }
            if state.interrupted { throw RecordingFailure.interrupted }
            let remaining = state.count - saved.cursor
            guard remaining >= 0 else { throw RecordingFailure.invalidAudio }
            if state.finished && remaining == 0 { break }
            if !state.finished && (remaining < SpeechWindow.earliest || state.count == scanned) {
                try await Task.sleep(for: .milliseconds(150))
                continue
            }
            scanned = state.count
            let input = try RecordingAudio.read(file, from: saved.cursor, count: min(remaining, SpeechWindow.limit))
            guard let window = SpeechWindow.next(input, finishing: state.finished && remaining <= SpeechWindow.limit)
            else {
                try await Task.sleep(for: .milliseconds(180))
                continue
            }
            let result = try await decode(window, language: saved.language)
            try Task.checkCancellation()
            let end = saved.cursor + (result?.consumed ?? window.samples.count)
            saved.parts.append(TranscriptPart(end: end, text: result?.text, continuous: window.continuous))
            try journal.commit(saved)
            await progress(saved, live?.snapshot.count ?? recorded)
            // There may already be more than one window waiting on disk.
            scanned = 0
        }

        // Only retry gaps. For a faint ending, the preceding words can confirm
        // silence, but we never replace or duplicate text already committed.
        for i in saved.parts.indices where saved.parts[i].text == nil {
            try Task.checkCancellation()
            let start = i == 0 ? 0 : saved.parts[i - 1].end
            let input = try RecordingAudio.read(file, from: start, count: saved.parts[i].end - start)
            let window = SpeechWindow(input, continuous: false)
            var context: (text: String, samples: [Float])?
            if i > 0, i == saved.parts.count - 1, window.possibleTrailingNoise,
                let prior = saved.parts[i - 1].text, !prior.isEmpty
            {
                let offset = i == 1 ? 0 : saved.parts[i - 2].end
                let length = saved.parts[i].end - offset
                if length <= SpeechWindow.limit {
                    context = (prior, try RecordingAudio.read(file, from: offset, count: length))
                }
            }
            let result = try await decode(window, language: saved.language, context: context)
            try Task.checkCancellation()
            if let result {
                saved.parts[i].text = result.text
                try journal.commit(saved)
                await progress(saved, saved.cursor)
            }
        }
        return saved
    }

    private func decode(
        _ window: SpeechWindow, language: String, context: (text: String, samples: [Float])? = nil
    ) async throws -> SpeechWindow.Decoded? {
        if window.quiet {
            return .init(text: "", consumed: window.samples.count)
        }
        do {
            let output = try await decoder.recognize(window, language: language)
            guard output.consumed > 0 && output.consumed <= window.samples.count else { return nil }
            if !output.text.isEmpty { return output }
            // A short breath can be part of a pause. A thrown decoder error,
            // sustained speech or a different contextual reading remains a gap.
            guard window.possibleTrailingNoise else { return nil }
            if window.samples.count < SpeechWindow.rate / 2 && context == nil { return output }
            guard let context else { return nil }
            let joined = try await decoder.recognize(SpeechWindow(context.samples, continuous: false), language: language)
            let prior = context.text.lowercased().trimmingCharacters(in: .punctuationCharacters)
            guard !prior.isEmpty, joined.consumed == context.samples.count,
                joined.text.lowercased().trimmingCharacters(in: .punctuationCharacters) == prior
            else { return nil }
            return output
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }
}
