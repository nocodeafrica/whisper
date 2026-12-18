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

        // Retry only missing ranges. Successful ranges never go back through Whisper.
        for i in saved.parts.indices where saved.parts[i].text == nil {
            try Task.checkCancellation()
            let start = i == 0 ? 0 : saved.parts[i - 1].end
            let input = try RecordingAudio.read(file, from: start, count: saved.parts[i].end - start)
            let result = try await decode(SpeechWindow(input, continuous: false), language: saved.language)
            try Task.checkCancellation()
            if let result {
                saved.parts[i].text = result.text
                try journal.commit(saved)
                await progress(saved, saved.cursor)
            }
        }
        return saved
    }

    private func decode(_ window: SpeechWindow, language: String) async throws -> SpeechWindow.Decoded? {
        if window.quiet {
            return .init(text: "", consumed: window.samples.count)
        }
        do {
            let output = try await decoder.recognize(window, language: language)
            guard output.consumed > 0 && output.consumed <= window.samples.count else { return nil }
            // A voiced range without recognized words stays recoverable. A very
            // short trailing breath should not block a finished transcript.
            if output.text.isEmpty && window.samples.count >= SpeechWindow.rate / 2 { return nil }
            return output
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }
}
