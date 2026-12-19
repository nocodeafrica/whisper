import SwiftData
import XCTest

@testable import FlowVoice

final class LiveTranscriptionTests: XCTestCase {
    private var directory: URL!
    private var journal: RecordingJournal!
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        journal = RecordingJournal(root: directory)
    }
    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    final class Probe: SpeechDecoder {
        var calls = [Int]()
        var fail = Set<Int>()
        func recognize(_ window: SpeechWindow, language: String) async throws -> SpeechWindow.Decoded {
            calls.append(window.samples.count)
            let number = Int((window.samples[0] * 100).rounded())
            if fail.contains(number) { throw RecordingFailure.invalidAudio }
            return .init(text: "section\(number)", consumed: window.samples.count)
        }
    }

    let rate = SpeechWindow.rate
    private func write(_ audio: RecordingAudio, _ value: Int, seconds: Int = 7) {
        audio.append([Float](repeating: Float(value) / 100, count: rate * seconds))
        audio.flush()
    }

    func testWindowPrefersPausesAndHoldsBackUnfinishedWords() throws {
        let sound = [Float](repeating: 0.1, count: rate * 4)
        XCTAssertNil(SpeechWindow.next(sound, finishing: false))
        let paused = try XCTUnwrap(SpeechWindow.next(sound + [Float](repeating: 0, count: rate), finishing: false))
        XCTAssertFalse(paused.continuous)
        XCTAssertTrue((4 * rate...5 * rate).contains(paused.samples.count))
        let full = try XCTUnwrap(SpeechWindow.next(sound + sound, finishing: false))
        XCTAssertTrue(full.continuous)
        let words = ["we", " really", " really", " agree"].enumerated().map { i, word in
            SpeechWindow.WordTiming(word: word, end: Float(i) + 4)
        }
        let part = full.aligned(text: "we really really agree", words: words)
        XCTAssertEqual(part.text, "we really really")
        XCTAssertEqual(part.consumed, 6 * rate)
        XCTAssertEqual(full.aligned(text: "all words", words: []).consumed, 7 * rate)
    }

    func testReconcilesForcedBoundaryButPreservesDeliberateRepetition() {
        var draft = TranscriptDraft(id: UUID(), date: Date(), language: "en", model: .fluidMini)
        draft.parts = [
            .init(end: rate, text: "ask not what your", continuous: true),
            .init(end: 2 * rate, text: "What your country can do for you"),
        ]
        XCTAssertEqual(draft.text, "ask not what your country can do for you")
        draft.parts[0].continuous = false
        XCTAssertEqual(draft.text, "ask not what your What your country can do for you")
        draft.parts[0] = .init(end: rate, text: "very", continuous: true)
        draft.parts[1].text = "very good"
        XCTAssertEqual(draft.text, "very very good")
    }

    func testHourOfBacklogUsesBoundedWindowsAndNoFinalReplay() async throws {
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        for i in 0..<514 { write(audio, 1 + (i % 70)) }
        write(audio, 20, seconds: 2)
        audio.finish()
        audio.flush()
        XCTAssertEqual(audio.snapshot.count, 3600 * rate)
        let probe = Probe()
        var commits = 0
        let result = try await LiveTranscriber(journal: journal, decoder: probe).run(draft, live: audio) { _, _ in
            commits += 1
        }
        XCTAssertEqual(commits, 515)
        XCTAssertEqual(result.cursor, 3600 * rate)
        XCTAssertEqual(result.missing, 0)
        XCTAssertEqual(probe.calls.reduce(0, +), 3600 * rate)
        XCTAssertEqual(probe.calls.max(), 7 * rate)
        XCTAssertEqual(probe.calls.last, 2 * rate)
        XCTAssertEqual(result.parts.compactMap(\.text), (0..<514).map { "section\(1+$0%70)" } + ["section20"])
        XCTAssertEqual(try journal.pending().first?.draft, result)
    }

    func testOneDecoderFailureDoesNotBlockLaterSectionsAndRetryOnlyReplaysGap() async throws {
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        for id in 1...4 { write(audio, id) }
        audio.finish()
        audio.flush()
        let decoder = Probe()
        decoder.fail = [2]
        let first = try await LiveTranscriber(journal: journal, decoder: decoder).run(draft, live: audio) { _, _ in }
        XCTAssertEqual(first.parts.map(\.text), ["section1", nil, "section3", "section4"])
        XCTAssertEqual(decoder.calls.count, 5)
        let recovery = RecordingJournal(root: directory)
        let item = try XCTUnwrap(recovery.pending().first)
        XCTAssertEqual(item.duration, 28)
        let url = directory.appending(path: "recording.wav")
        try recovery.export(item, to: url)
        XCTAssertEqual((try url.resourceValues(forKeys: [.fileSizeKey])).fileSize, item.samples * 2 + 44)
        let reader = try PublicSpeechFixture.wav(url)
        XCTAssertEqual(reader.count, item.samples)
        let retry = Probe()
        let finished = try await LiveTranscriber(journal: recovery, decoder: retry).run(
            item.draft, recorded: item.samples
        ) { _, _ in }
        XCTAssertEqual(retry.calls, [7 * rate])
        XCTAssertEqual(finished.text, "section1 section2 section3 section4")
        XCTAssertEqual(finished.missing, 0)
        XCTAssertEqual(finished.cursor, item.samples)
    }

    func testCaptureContinuesWhileDecodingAndFinishDrainsSubsecondTail() async throws {
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        let probe = Probe()
        write(audio, 1)
        let result = try await LiveTranscriber(journal: journal, decoder: probe).run(draft, live: audio) { value, _ in
            if value.parts.count == 1 {
                XCTAssertFalse(audio.snapshot.finished)
                XCTAssertEqual(try? self.journal.pending().first?.draft.text, "section1")
                self.write(audio, 2)
                audio.append([Float](repeating: 0.03, count: 3200))
                audio.finish()
            }
        }
        XCTAssertEqual(probe.calls, [7 * rate, 7 * rate, 3200])
        XCTAssertEqual(result.text, "section1 section2 section3")
        XCTAssertEqual(result.cursor, 14 * rate + 3200)
    }

    func testInterruptedMidPhraseCanResumeAfterProcessExit() async throws {
        let key = "FLOWVOICE_EXIT_FIXTURE"
        if let parent = ProcessInfo.processInfo.environment[key] {
            // Intentionally leave the writer open and bypass normal termination.
            let store = RecordingJournal(root: URL(fileURLWithPath: parent))
            let (draft, audio) = try store.begin(language: "en", model: .fluidMini)
            write(audio, 1)
            _ = try await LiveTranscriber(journal: store, decoder: Probe()).run(draft, live: audio) { _, _ in
                self.write(audio, 2, seconds: 2)
                Darwin._exit(81)
            }
            return
        }
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        child.arguments = [
            "xctest", "-XCTest",
            "FlowVoiceTests.LiveTranscriptionTests/testInterruptedMidPhraseCanResumeAfterProcessExit",
            Bundle(for: Self.self).bundlePath,
        ]
        var environment = ProcessInfo.processInfo.environment
        environment[key] = directory.path
        child.environment = environment
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        child.waitUntilExit()
        XCTAssertEqual(child.terminationStatus, 81)
        let recording = try XCTUnwrap(journal.pending().first)
        XCTAssertEqual(recording.draft.text, "section1")
        XCTAssertEqual(recording.draft.cursor, 7 * rate)
        XCTAssertEqual(recording.samples, 9 * rate)
        let retry = Probe()
        let result = try await LiveTranscriber(journal: journal, decoder: retry).run(
            recording.draft, recorded: recording.samples
        ) { _, _ in }
        XCTAssertEqual(retry.calls, [2 * rate])
        XCTAssertEqual(result.text, "section1 section2")
        XCTAssertEqual(result.cursor, 9 * rate)
    }

    func testBrokenInputDoesNotSpliceLaterSamplesIntoRecovery() async throws {
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        write(audio, 1, seconds: 3)
        audio.inputDidFail()
        write(audio, 2, seconds: 2)
        audio.finish()
        audio.flush()
        do {
            _ = try await LiveTranscriber(journal: journal, decoder: Probe()).run(draft, live: audio) { _, _ in }
            XCTFail("The capture must report an interruption")
        } catch RecordingFailure.interrupted {}
        let item = try XCTUnwrap(journal.pending().first)
        XCTAssertEqual(item.samples, 3 * rate)
        let saved = try await LiveTranscriber(journal: journal, decoder: Probe()).run(
            item.draft, recorded: item.samples
        ) { _, _ in }
        XCTAssertEqual(saved.text, "section1")
    }

    func testWriterOverloadFailsVisiblyAndRetainsAcceptedAudio() async throws {
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        write(audio, 1, seconds: 3)
        audio.append([Float](repeating: 0.2, count: rate * 11))
        audio.finish()
        audio.flush()
        XCTAssertTrue(audio.snapshot.failed)
        do {
            _ = try await LiveTranscriber(journal: journal, decoder: Probe()).run(draft, live: audio) { _, _ in }
            XCTFail("An incomplete capture must not become a successful transcript")
        } catch RecordingFailure.storage {}
        XCTAssertEqual(try journal.pending().first?.samples, rate * 3)
    }

    @MainActor func testHistoryCommitIsIdempotentAndCleanupSurvivesRestart() async throws {
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        write(audio, 3)
        audio.finish()
        audio.flush()
        let saved = try await LiveTranscriber(journal: journal, decoder: Probe()).run(draft, live: audio) { _, _ in }
        let container = try ModelContainer(
            for: TranscriptionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = HistoryStore(context: container.mainContext)
        var incomplete = saved
        incomplete.parts[0].text = nil
        XCTAssertThrowsError(
            try store.saveRecording(incomplete, text: incomplete.text, enhanced: false, source: "FlowVoice"))
        XCTAssertEqual(store.totalCount(), 0)
        XCTAssertEqual(try journal.pending().count, 1)
        try store.saveRecording(saved, text: saved.text, enhanced: false, source: "FlowVoice")
        try store.saveRecording(saved, text: saved.text, enhanced: false, source: "FlowVoice")
        XCTAssertEqual(store.totalCount(), 1)
        XCTAssertEqual(store.fetchRecent(limit: 1).first?.duration, 7)
        let app = AppDelegate(dictionary: PersonalDictionary(directory: directory), journal: journal)
        app.appState.attachStore(store)
        app.refreshDrafts()
        XCTAssertTrue(app.appState.recoverable.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: journal.audio(draft.id).path))
    }

    private final class TestInput: RecordingInput {
        var onAudioLevel: ((Float) -> Void)?
        var sink: RecordingAudio?
        var isRunning: Bool { sink != nil }
        func startRecording(microphoneUID: String, recording: RecordingAudio?) throws { sink = recording }
        func stopRecording() -> [Float] {
            sink = nil
            return []
        }
    }

    @MainActor func testAppSavesOnceWithoutReplayingOrLosingLateAudio() async throws {
        let input = TestInput()
        let decoder = Probe()
        let domain = "FlowVoiceIntegration." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let app = AppDelegate(
            dictionary: PersonalDictionary(directory: directory), settings: SettingsManager(defaults: defaults),
            journal: journal, input: input, decoder: decoder)
        let container = try ModelContainer(
            for: TranscriptionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let history = HistoryStore(context: container.mainContext)
        let state = app.appState
        state.isModelLoaded = true
        state.attachStore(history)
        app.beginRecording(mode: .dictation, target: nil)
        let writer = try XCTUnwrap(input.sink)
        for i in 1...9 { write(writer, i) }
        for _ in 0..<200 {
            if state.liveDraft?.parts.count == 9 { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(state.recordingState, .recording)
        XCTAssertEqual(state.liveDraft?.parts.count, 9)
        XCTAssertEqual(state.currentTranscript, "section9")
        XCTAssertEqual(try journal.pending().first?.draft.cursor, 63 * rate)
        XCTAssertEqual(history.totalCount(), 0)
        write(writer, 10, seconds: 2)
        app.finishRecording()
        app.finishRecording()
        for _ in 0..<200 {
            if history.totalCount() > 0 { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let saved = try XCTUnwrap(history.fetchAll().first)
        XCTAssertEqual(history.totalCount(), 1)
        XCTAssertEqual(
            saved.text.split(whereSeparator: \.isWhitespace).map(String.init), (1...10).map { "section\($0)" })
        XCTAssertEqual(saved.duration, 65)
        XCTAssertFalse(saved.wasEnhanced)
        XCTAssertEqual(decoder.calls.count, 10)
        XCTAssertEqual(decoder.calls.last, 2 * rate)
        XCTAssertTrue(try journal.pending().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: journal.audio(saved.id).path))
    }

    @MainActor func testLongCancelKeepsRecordingUntilExplicitDiscard() async throws {
        let input = TestInput()
        let app = AppDelegate(
            dictionary: PersonalDictionary(directory: directory), journal: journal, input: input, decoder: Probe())
        let state = app.appState
        state.isModelLoaded = true
        app.beginRecording(mode: .dictation, target: nil)
        let writer = try XCTUnwrap(input.sink)
        write(writer, 1)
        write(writer, 2)
        state.recordingStartTime = Date().addingTimeInterval(-14)
        app.cancelRecording()
        for _ in 0..<180 {
            if !state.recoverable.isEmpty { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let interrupted = try XCTUnwrap(state.recoverable.first)
        XCTAssertEqual(interrupted.duration, 14)
        XCTAssertFalse(input.isRunning)
        app.discardRecording(interrupted)
        XCTAssertTrue(try journal.pending().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: journal.audio(interrupted.id).path))
    }

    func testHourOfRealSpeech() async throws {
        guard ProcessInfo.processInfo.environment["FLOWVOICE_HOUR"] == "1" else {
            throw XCTSkip("Opt in with FLOWVOICE_HOUR=1 for 60 repetitions of a one-minute spoken recording.")
        }
        let fixture = try PublicSpeechFixture.directory()
        let source = try PublicSpeechFixture.samples(in: fixture, named: "eng-0127")
        XCTAssertFalse(source.isEmpty)
        // 20 complete five-word phrases per minute with a natural pause, no clipped words.
        let pause = 3 * rate - source.count
        guard pause > 0 else { return XCTFail("Expected eng-0127 to be shorter than three seconds.") }
        let phrase = source + [Float](repeating: 0, count: pause)
        let clip = Array(repeating: phrase, count: 20).flatMap { $0 }
        let engine = TranscriptionEngine()
        try await engine.loadModel()
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        let clock = ProcessInfo.processInfo.systemUptime
        var secondsToFirst: TimeInterval?
        var stoppedAt: TimeInterval?
        var nextMilestone = 600
        // Supply audio faster than real time. Keep the last second back until
        // the worker catches up, then time precisely the work left at Finish.
        let packet = Array(clip.prefix(rate))
        for m in 0..<60 {
            for s in 0..<(m == 59 ? 59 : 60) {
                audio.append(Array(clip[s * rate..<(s + 1) * rate]))
                if s % 6 == 0 { audio.flush() }
            }
            audio.flush()
        }
        XCTAssertFalse(audio.snapshot.failed)
        let transcriber = LiveTranscriber(journal: journal, decoder: engine)
        let result = try await transcriber.run(draft, live: audio) { value, count in
            if secondsToFirst == nil { secondsToFirst = ProcessInfo.processInfo.systemUptime - clock }
            if value.cursor >= nextMilestone * self.rate {
                NSLog(
                    "Hour check: %d seconds, %d sections, %d gaps", value.cursor / self.rate, value.parts.count,
                    value.missing)
                nextMilestone += 600
            }
            if stoppedAt == nil && count - value.cursor < SpeechWindow.limit {
                stoppedAt = ProcessInfo.processInfo.systemUptime
                audio.append(Array(clip.suffix(packet.count)))
                audio.finish()
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        let stop = try XCTUnwrap(stoppedAt)
        print(
            "HOUR seconds=\(result.cursor/rate) chunks=\(result.parts.count) words=\(result.text.split(whereSeparator:\.isWhitespace).count) gaps=\(result.missing) elapsed=\(now-clock) finish=\(now-stop)"
        )
        XCTAssertEqual(result.cursor, 3600 * rate)
        let words = result.text.lowercased().split(whereSeparator: { !$0.isLetter })
        XCTAssertEqual(words.filter { $0 == "listed" }.count, 1200)
        XCTAssertEqual(words.filter { $0 == "borders" }.count, 1200)
        XCTAssertEqual(words.count, 6000)
        XCTAssertEqual(result.missing, 0)
        XCTAssertEqual(try journal.pending().first?.draft, result)
    }

    @MainActor func testFullFluidPath() async throws {
        let directoryPCM = try PublicSpeechFixture.directory()
        let words = try PublicSpeechFixture.samples(in: directoryPCM, named: "eng-0127")
        let phrase = words + [Float](repeating: 0, count: 3 * rate - words.count)
        let input = TestInput()
        let engine = TranscriptionEngine()
        try await engine.loadModel()
        let domain = "FlowVoiceProof." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("medium", forKey: "selectedModel")
        defaults.set("zu", forKey: "language")
        let app = AppDelegate(
            dictionary: PersonalDictionary(directory: directory),
            settings: SettingsManager(defaults: defaults), journal: journal, input: input, decoder: engine
        )
        let container = try ModelContainer(
            for: TranscriptionRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let history = HistoryStore(context: container.mainContext)
        let state = app.appState
        state.isModelLoaded = true
        state.preserveConversation = true
        state.studio.purpose = .dictate
        state.attachStore(history)
        app.beginRecording(mode: .dictation, target: nil)
        let writer = try XCTUnwrap(input.sink)
        for _ in 1...21 {
            writer.append(phrase)
            writer.flush()
        }
        for _ in 0..<600 {
            if (state.liveDraft?.cursor ?? 0) >= 58 * rate { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let live = try XCTUnwrap(state.liveDraft)
        XCTAssertEqual(live.language, "en")
        XCTAssertEqual(live.model, .fluidMini)
        XCTAssertGreaterThanOrEqual(live.cursor, 58 * rate)
        XCTAssertEqual(live.missing, 0)
        XCTAssertEqual(try journal.pending().first?.draft.cursor, live.cursor)
        XCTAssertEqual(history.totalCount(), 0)
        let time = ProcessInfo.processInfo.systemUptime
        app.finishRecording()
        app.finishRecording()
        for _ in 0..<600 {
            if history.totalCount() > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let saved = try XCTUnwrap(history.fetchAll().first)
        XCTAssertEqual(history.totalCount(), 1)
        XCTAssertEqual(saved.duration, 63)
        XCTAssertFalse(saved.wasEnhanced)
        let terms = saved.text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        XCTAssertEqual(
            terms,
            Array(repeating: ["listed", "buildings", "in", "the", "borders"], count: 21).flatMap { $0 })
        XCTAssertTrue(try journal.pending().isEmpty)
        print(
            "PATH seconds=63 live=\(live.cursor / rate) finalWords=\(terms.count) saved=\(history.totalCount()) finish=\(ProcessInfo.processInfo.systemUptime-time)"
        )
    }

    func testRecoveryReplaysOnlyOldMissingAudio() async throws {
        let fixture = try PublicSpeechFixture.directory()
        let source = try PublicSpeechFixture.samples(in: fixture, named: "eng-0127")
        let phrase = source + [Float](repeating: 0, count: 3 * rate - source.count)
        let (draft, audio) = try journal.begin(language: "en", model: .medium)
        audio.append(phrase)
        audio.append(phrase)
        audio.append(phrase)
        audio.finish()
        audio.flush()
        var saved = draft
        saved.parts = [.init(end: 3 * rate, text: "Already saved."), .init(end: 6 * rate, text: nil)]
        try journal.commit(saved)
        let journalAfterRestart = RecordingJournal(root: directory)
        let pending = try XCTUnwrap(journalAfterRestart.pending().first)
        let engine = TranscriptionEngine()
        try await engine.loadModel()
        let replay = try await LiveTranscriber(journal: journalAfterRestart, decoder: engine).run(
            pending.draft, recorded: pending.samples
        ) { _, _ in }
        XCTAssertEqual(replay.parts.first?.text, "Already saved.")
        XCTAssertEqual(replay.cursor, 9 * rate)
        XCTAssertEqual(replay.missing, 0)
        XCTAssertEqual(replay.parts.count, 3)
        for part in replay.parts.dropFirst() {
            XCTAssertEqual(
                part.text?.lowercased().trimmingCharacters(in: .punctuationCharacters),
                "listed buildings in the borders")
        }
        print("RECOVERY preservedFirst=1 repairedGap=1 decodedTail=1 gaps=\(replay.missing)")
    }

    func testTrailingUnclearWordStaysRecoverable() async throws {
        struct Uncertain: SpeechDecoder {
            let combined: String
            func recognize(_ window: SpeechWindow, language: String) async throws -> SpeechWindow.Decoded {
                .init(
                    text: window.samples.count > SpeechWindow.rate ? combined : "",
                    consumed: window.samples.count)
            }
        }
        // Deliberately faint. An empty tail read alone does not settle a disagreement.
        let (draft, audio) = try journal.begin(language: "en", model: .fluidMini)
        write(audio, 8, seconds: 3)
        audio.append([Float](repeating: 0.002, count: rate * 3 / 4))
        audio.finish()
        audio.flush()
        var saved = draft
        saved.parts = [
            .init(end: 3 * rate, text: "I said."), .init(end: audio.snapshot.count, text: nil),
        ]
        try journal.commit(saved)
        for (heard, gaps) in [("I said no", 1), ("I said", 0)] {
            let replay = try await LiveTranscriber(journal: journal, decoder: Uncertain(combined: heard))
                .run(saved, recorded: audio.snapshot.count) { _, _ in }
            XCTAssertEqual(replay.missing, gaps)
            XCTAssertEqual(replay.parts.first?.text, "I said.")
        }
    }

    func testTrailingSpokenNegative() async throws {
        guard let path = ProcessInfo.processInfo.environment["FLOWVOICE_NEGATIVE_WAV"] else {
            throw XCTSkip("Set FLOWVOICE_NEGATIVE_WAV to a mono 16 kHz clip of the word no.")
        }
        let no = try PublicSpeechFixture.wav(URL(fileURLWithPath: path))
        let peak = try XCTUnwrap(no.map { abs($0) }.max())
        XCTAssertGreaterThan(peak, 0)
        let directory = try PublicSpeechFixture.directory()
        let prior = try PublicSpeechFixture.samples(in: directory, named: "eng-0127")
        let engine = TranscriptionEngine()
        try await engine.loadModel()
        for amplitude: Float in [0.18, 0.035, 0.009] {
            let (old, writer) = try journal.begin(language: "en", model: .fluidMini)
            writer.append(prior)
            writer.append(no.map { $0 * amplitude / peak } + [Float](repeating: 0, count: rate / 5))
            writer.finish()
            writer.flush()
            var draft = old
            draft.parts = [.init(end: prior.count, text: "Listed buildings in the borders.")]
            try journal.commit(draft)
            let result = try await LiveTranscriber(journal: journal, decoder: engine)
                .run(draft, recorded: writer.snapshot.count) { _, _ in }
            let last = result.parts.last?.text?.lowercased().trimmingCharacters(
                in: .punctuationCharacters)
            print("NEGATIVE peak=\(amplitude) heard=\(last ?? "recoverable")")
            XCTAssertEqual(last, "no")
        }
    }

}
