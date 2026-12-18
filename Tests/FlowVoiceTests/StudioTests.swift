import AppKit
import SwiftData
import WhisperKit
import XCTest

@testable import FlowVoice

private enum PriorSchema {
    @Model final class TranscriptionRecord {
        var id: UUID
        var text: String
        var date: Date
        var duration: TimeInterval
        var wasEnhanced: Bool
        var statusRaw: String
        var isPinned: Bool
        var appName: String?
        init(id: UUID) {
            self.id = id
            text = "A recording from 3.1"
            date = Date()
            duration = 61
            wasEnhanced = false
            statusRaw = "success"
            isPinned = true
            appName = "Notes"
        }
    }
}

final class StudioTests: XCTestCase {
    private var folder: URL!
    private var settings: SettingsManager!
    private var domain: String!
    override func setUpWithError() throws {
        domain = "StudioTests." + UUID().uuidString
        settings = SettingsManager(defaults: UserDefaults(suiteName: domain)!)
        folder = FileManager.default.temporaryDirectory.appending(path: domain!)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        settings.defaults.removePersistentDomain(forName: domain)
        try FileManager.default.removeItem(at: folder)
    }

    @MainActor private func app() throws -> AppDelegate {
        let app = AppDelegate(
            dictionary: PersonalDictionary(directory: folder), settings: settings,
            journal: RecordingJournal(root: folder))
        let db = try ModelContainer(
            for: TranscriptionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        app.appState.attachStore(HistoryStore(context: db.mainContext))
        return app
    }

    @MainActor func testOnDiskUpgradeAndReopen() async throws {
        let url = folder.appending(path: "prior.store")
        let id = UUID()
        try autoreleasepool {
            let db = try ModelContainer(
                for: PriorSchema.TranscriptionRecord.self, configurations: ModelConfiguration(url: url))
            db.mainContext.insert(PriorSchema.TranscriptionRecord(id: id))
            try db.mainContext.save()
        }
        try autoreleasepool {
            let db = try ModelContainer(for: TranscriptionRecord.self, configurations: ModelConfiguration(url: url))
            let history = HistoryStore(context: db.mainContext)
            let row = try XCTUnwrap(history.recording(id))
            XCTAssertEqual(row.text, "A recording from 3.1")
            XCTAssertTrue(row.isPinned)
            XCTAssertEqual(row.source, "Notes")
            XCTAssertNil(row.english)
            try history.saveResult("English result", for: id, english: true)
        }
        let db = try ModelContainer(for: TranscriptionRecord.self, configurations: ModelConfiguration(url: url))
        let history = HistoryStore(context: db.mainContext)
        XCTAssertEqual(history.totalCount(), 1)
        XCTAssertEqual(history.search("English result").first?.sourceText, "A recording from 3.1")
    }

    final class Reply: TextWriting {
        var calls = 0
        var fail: Int?
        var answers = [String]()
        var inputs = [String]()
        func complete(instruction: String, source: String) async throws -> String {
            calls += 1
            inputs.append(source)
            if calls == fail { throw StudioError.incomplete }
            return answers.isEmpty ? "English \(calls)" : answers.removeFirst()
        }
    }

    @MainActor func testTranslationFailureNeverPublishesFragmentsOrChangesOriginal() async throws {
        let app = try app()
        let store = try XCTUnwrap(app.appState.historyStore)
        let value = String(repeating: "Umhlaba omuhle. ", count: 320)
        var draft = TranscriptDraft(id: UUID(), date: Date(), language: "zu", model: .small)
        draft.parts = [.init(end: 48000, text: value)]
        draft.plan = SessionPlan(purpose: .dictate, translate: true)
        let record = try store.saveRecording(draft, text: value, enhanced: false, source: "Notes")
        let fake = Reply()
        fake.fail = 2
        let request = app.makeRequest(record: record, plan: try XCTUnwrap(draft.plan))
        await app.generate(record, request: request, translate: true, compose: false, writer: fake)
        XCTAssertEqual(fake.calls, 2)
        XCTAssertEqual(record.sourceText, value)
        XCTAssertNil(record.english)
        XCTAssertNotNil(app.appState.studio.failures[record.id])
        let retry = Reply()
        await app.generate(record, request: request, translate: true, compose: false, writer: retry)
        XCTAssertEqual(retry.inputs.joined(), value)
        XCTAssertNotNil(record.english)
        XCTAssertNil(app.appState.studio.failures[record.id])
        let previous = record.english
        let unsure = Reply()
        unsure.answers = ["[UNSURE]"]
        await app.generate(record, request: request, translate: true, compose: false, writer: unsure)
        XCTAssertEqual(record.english, previous)
        store.updateText(record, to: "Edited version")
        XCTAssertEqual(record.sourceText, value)
        XCTAssertEqual(store.search("omuhle").first?.id, draft.id)
        XCTAssertEqual(HistoryFilter(query: "English").matches(store.fetchAll()).count, 1)
        store.delete(record)
        XCTAssertThrowsError(try store.saveResult("late response", for: draft.id, english: true))
        XCTAssertEqual(store.totalCount(), 0)
    }

    @MainActor func testApprovedMemoryIsScopedRevisedAndForgettable() async throws {
        let app = try app()
        let studio = app.appState.studio
        XCTAssertFalse(studio.library.memory)
        studio.newTopic = "Pricing"
        studio.newDetail = "Charge 5 dollars"
        studio.remember()
        let first = studio.project.id
        studio.newTopic = "pricing"
        studio.newDetail = "Keep the app free"
        studio.remember()
        XCTAssertEqual(studio.project.facts.count, 2)
        XCTAssertEqual(studio.project.current.count, 1)
        XCTAssertFalse(studio.context(first, for: "price").contains("dollars"))
        XCTAssertTrue(studio.context(first, for: "price").contains("free"))
        let id = UUID()
        var d = TranscriptDraft(id: id, date: Date(), language: "en", model: .small, plan: studio.plan)
        d.parts = [.init(end: 300, text: "Launch is on Friday")]
        try app.appState.historyStore?.saveRecording(d, text: d.text, enhanced: false, source: "Notes")
        XCTAssertEqual(app.memorySources("When is launch?").first?.id, id)
        studio.addProject("Different")
        XCTAssertTrue(app.memorySources("launch").isEmpty)
        XCTAssertEqual(studio.context(studio.project.id, for: "price"), "")
        studio.library.selectedProject = first
        studio.library.memory = false
        XCTAssertEqual(studio.context(first, for: "price"), "")
        XCTAssertTrue(app.memorySources("launch").isEmpty)
        let reopened = Studio(defaults: settings.defaults)
        XCTAssertEqual(reopened.project.current.first?.detail, "Keep the app free")
        reopened.forget(topic: "Pricing")
        XCTAssertTrue(reopened.project.facts.isEmpty)
    }

    @MainActor func testMeetingFlagsAndResolutions() async throws {
        var notes = MeetingNotes(goal: "delivery date")
        var d = TranscriptDraft(id: UUID(), date: Date(), language: "en", model: .small)
        d.parts = [
            .init(end: 48000, text: "We decided to keep it. I'll send the quote."),
            .init(end: 96000, text: "Can we also add a dashboard? Change price to 20."),
        ]
        let facts = [ProjectFact(topic: "price", detail: "Free")]
        notes.update(d, facts: facts)
        notes.update(d, facts: facts)
        XCTAssertEqual(Set(notes.visible.map(\.kind)), Set(MeetingNotes.Category.allCases))
        XCTAssertTrue(notes.report.contains("Free"))
        XCTAssertFalse(notes.goalMentioned)
        notes.dismissed.insert(try XCTUnwrap(notes.visible.first(where: { $0.kind == .question })).id)
        XCTAssertFalse(notes.visible.contains { $0.kind == .question })
        notes.consider("The delivery date is Monday.", sample: 96000, facts: facts)
        XCTAssertTrue(notes.goalMentioned)
    }

    @MainActor func testCustomWorkflowTriggerAndSafeImport() async throws {
        let app = try app()
        let studio = app.appState.studio
        let recipe = Recipe(name: "Quick call", instructions: "Extract objections.")
        studio.saveRecipe(recipe)
        let decoded = try Recipe.imported(JSONEncoder().encode(recipe))
        XCTAssertNotEqual(recipe.id, decoded.id)
        XCTAssertEqual(recipe.instructions, decoded.instructions)
        XCTAssertThrowsError(try Recipe.imported(Data(repeating: 1, count: 40000)))
        XCTAssertThrowsError(try Recipe.imported(Data("{}".utf8)))
        XCTAssertEqual(studio.session(studio.plan, for: "Run workflow quick call. Notes").recipe?.id, recipe.id)
        XCTAssertEqual(studio.session(studio.plan, for: "Run workflow quick caller").purpose, .dictate)
        XCTAssertEqual(studio.session(studio.plan, for: "They said run workflow quick call").purpose, .dictate)
        let request = DraftRequest(
            plan: .init(purpose: .workflow, translate: false, recipe: recipe), text: "Client changed the timeline.",
            context: "", evidence: "")
        XCTAssertTrue(request.outline.contains(recipe.instructions))
    }

    @MainActor func testMarkedImageSurvivesInterruptionAndExport() async throws {
        let journal = RecordingJournal(root: folder)
        let plan = SessionPlan(purpose: .point, translate: false)
        var (draft, audio) = try journal.begin(language: "en", model: .small, plan: plan)
        audio.append([Float](repeating: 0.03, count: 64000))
        audio.finish()
        audio.flush()
        draft.parts = [.init(end: 32000, text: "First point"), .init(end: 64000, text: "Move this button here")]
        try journal.commit(draft)
        let bounds = CGSize(width: 320, height: 200)
        let crop = PointFrame.crop(at: CGPoint(x: 1200, y: 890), in: CGSize(width: 1300, height: 900))
        XCTAssertEqual(crop.maxX, 1300)
        XCTAssertEqual(crop.maxY, 900)
        let cg = try XCTUnwrap(
            CGContext(
                data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        cg.setFillColor(CGColor(gray: 0.8, alpha: 1))
        cg.fill(CGRect(origin: .zero, size: bounds))
        let data = try PointFrame.annotate(
            try XCTUnwrap(cg.makeImage()), size: bounds, point: CGPoint(x: 180, y: 80), trail: [.init(x: 20, y: 10)],
            number: 1)
        let frame = PointFrame(number: 1, sample: 38000, app: "Example", surroundingText: "", jpeg: data)
        try journal.storeMark(frame, draft: draft.id)
        let item = try XCTUnwrap(journal.pending().first)
        XCTAssertEqual(item.draft.plan, plan)
        let frames = try journal.marks(item.draft)
        XCTAssertEqual(frames.first?.surroundingText, "Move this button here")
        let app = try app()
        let store = try XCTUnwrap(app.appState.historyStore)
        let record = try store.saveRecording(
            draft, text: draft.text, enhanced: false, source: "Example", frames: frames)
        try journal.discard(draft.id)
        XCTAssertEqual(record.frames.first?.jpeg, data)
        try PointFrame.export(record.frames, brief: "Do this", to: folder)
        let output = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first {
                $0.lastPathComponent.hasPrefix("FlowVoice review ")
            })
        XCTAssertNotNil(NSImage(contentsOf: output.appending(path: "mark-1.jpg")))
        if let root = ProcessInfo.processInfo.environment["FLOWVOICE_STUDIO_FIXTURES"] {
            let base = URL(filePath: root)
            let writer = LocalWriter(root: base.appending(path: "ollama/models"))
            defer { writer.stop() }
            let description = try await writer.describe(frame)
            XCTAssertFalse(description.isEmpty)
            try description.write(to: base.appending(path: "mark-description.txt"), atomically: true, encoding: .utf8)
        }
        XCTAssertTrue(
            try String(contentsOf: output.appending(path: "Brief.md"), encoding: .utf8).contains(
                "Move this button here"))
    }

    func testLanguageRoutesAndAudioBounds() throws {
        let codes = ["en", "af", "zu", "xh", "nso", "tn", "ss", "nr", "st", "ve", "ts", "ny", "yao", "sw"]
        XCTAssertEqual(Set(Flow.languages.map(\.0)).intersection(codes).count, 14)
        XCTAssertEqual(Set(Flow.languages.map(\.0)).count, Flow.languages.count)
        XCTAssertNil(SpeechPack.pack("af"))
        XCTAssertNil(SpeechPack.pack("sw"))
        XCTAssertEqual(SpeechPack.pack("yao"), .omni)
        XCTAssertEqual(SpeechPack.pack("st"), .sotho)
        XCTAssertFalse(SpeechPack.omni.installed(in: folder))
        let samples: [Float] = [-1, 0, 0.3, 1, 1.3, -1.3]
        XCTAssertEqual(RegionalDecoder.wav(samples).count, 44 + samples.count * 2)
        let split = String(repeating: "👩🏽‍💻 Umlayezo! ", count: 220)
        XCTAssertEqual(WritingEngine.sections(split, limit: 18).joined(), split)
    }

    @MainActor func testLiveEnglishCacheAndCorrectedSource() async throws {
        let app = try app()
        let store = try XCTUnwrap(app.appState.historyStore)
        let journal = RecordingJournal(root: folder)
        let plan = SessionPlan(purpose: .dictate, translate: true)
        var (draft, audio) = try journal.begin(language: "zu", model: .small, plan: plan)
        audio.finish()
        audio.flush()
        draft.parts = [.init(end: 64000, text: "Sanibonani."), .init(end: 96000, text: "Ngiyabonga.")]
        try journal.commit(draft)
        let cache = EnglishProgress(cursor: 64000, prefix: "Sanibonani.", translated: "Good day.")
        try journal.saveEnglish(cache, id: draft.id)
        XCTAssertEqual(journal.english(draft), cache)
        var changed = draft
        changed.parts[0].text = "Repaired gap."
        XCTAssertEqual(journal.english(changed), EnglishProgress())
        let row = try store.saveRecording(draft, text: draft.text, enhanced: false, source: "Notes", progress: cache)
        try journal.discard(draft.id)
        let writer = Reply()
        writer.answers = ["Thank you."]
        await app.generate(
            row, request: app.makeRequest(record: row, plan: plan), translate: true, compose: false, writer: writer)
        XCTAssertEqual(writer.inputs, ["Ngiyabonga."])
        XCTAssertEqual(row.english, "Good day.\n\nThank you.")
        XCTAssertNil(row.pendingEnglish)
        XCTAssertEqual(row.sourceText, "Sanibonani. Ngiyabonga.")
        var notes = MeetingNotes()
        notes.classify("0 decision\n1 task\n1 task\n900 question\ninvented promise", in: draft, range: 0..<2)
        XCTAssertEqual(notes.items.map(\.quote), ["Sanibonani.", "Ngiyabonga."])
        XCTAssertEqual(
            TranscriptEditor.checks(
                from: "## Objective\nBlue\n## Acceptance checks\n- [ ] It moves.\n- [ ] It’s blue."),
            ["It moves.", "It’s blue."])
    }

    private final class FixtureInput: RecordingInput {
        var onAudioLevel: ((Float) -> Void)?
        var sink: RecordingAudio?
        var isRunning: Bool { sink != nil }
        func startRecording(microphoneUID: String, recording: RecordingAudio?) throws { sink = recording }
        func stopRecording() -> [Float] {
            sink = nil
            return []
        }
    }
    struct PackDecoder: SpeechDecoder {
        let decoder: RegionalDecoder
        func recognize(_ window: SpeechWindow, language: String) async throws -> SpeechWindow.Decoded {
            try await decoder.recognize(window, pack: XCTUnwrap(SpeechPack.pack(language)))
        }
    }
    @MainActor func testSpeakToEnglishEndToEnd() async throws {
        guard let root = ProcessInfo.processInfo.environment["FLOWVOICE_STUDIO_FIXTURES"] else {
            throw XCTSkip("Optional public audio and model fixtures")
        }
        let base = URL(filePath: root)
        let input = FixtureInput()
        let journal = RecordingJournal(root: folder)
        let decoder = PackDecoder(decoder: RegionalDecoder(root: base.appending(path: "speech")))
        let app = AppDelegate(
            dictionary: PersonalDictionary(directory: folder), settings: settings, journal: journal, input: input,
            decoder: decoder)
        let db = try ModelContainer(
            for: TranscriptionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = HistoryStore(context: db.mainContext)
        let state = app.appState
        state.attachStore(store)
        state.studio.writer = LocalWriter(root: base.appending(path: "ollama/models"))
        defer { state.studio.writer.stop() }
        state.studio.region.ready.insert(.nguni)
        state.isModelLoaded = true
        state.language = "zu"
        state.studio.library.translate = true
        app.beginRecording(mode: .dictation, target: nil)
        let sink = try XCTUnwrap(input.sink)
        let sound = try AudioProcessor.loadAudioAsFloatArray(fromPath: base.appending(path: "clips/zul2.wav").path)
        sink.append(sound)
        sink.flush()
        app.finishRecording()
        for _ in 0..<700 {
            if store.fetchAll().first?.english != nil || !state.studio.failures.isEmpty { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let row = try XCTUnwrap(store.fetchAll().first)
        XCTAssertEqual(row.sourceText, try String(contentsOf: base.appending(path: "clips/zul2.txt"), encoding: .utf8))
        XCTAssertEqual(row.spokenLanguage, "zu")
        let english = try XCTUnwrap(row.english)
        XCTAssertTrue(english.lowercased().contains("time") || english.lowercased().contains("while"), english)
        XCTAssertTrue(try journal.pending().isEmpty)
        XCTAssertEqual(store.totalCount(), 1)
    }

    func testWhisperRegionalRoutes() async throws {
        guard let root = ProcessInfo.processInfo.environment["FLOWVOICE_STUDIO_FIXTURES"] else {
            throw XCTSkip("Optional public audio and model fixtures")
        }
        let base = URL(filePath: root)
        let engine = TranscriptionEngine()
        try await engine.loadModel(.small)
        var report = ""
        for (code, language) in [("eng", "en"), ("afr", "af"), ("swh", "sw")] {
            for index in 0..<3 {
                let key = "clips/\(code)\(index)"
                let audio = try AudioProcessor.loadAudioAsFloatArray(fromPath: base.appending(path: key + ".wav").path)
                let expected = try String(contentsOf: base.appending(path: key + ".txt"), encoding: .utf8)
                let out = try await engine.recognize(SpeechWindow(audio, continuous: false), language: language)
                report += [code, String(index), "Small", expected, out.text].joined(separator: "\t") + "\n"
                XCTAssertEqual(out.consumed, audio.count)
            }
        }
        try report.write(to: base.appending(path: "whisper.tsv"), atomically: true, encoding: .utf8)
    }

    @MainActor func testLocalRecognitionAndWriting() async throws {
        guard let root = ProcessInfo.processInfo.environment["FLOWVOICE_STUDIO_FIXTURES"] else {
            throw XCTSkip("Optional local speech and assistant fixtures")
        }
        let base = URL(filePath: root)
        let model = RegionalDecoder(root: base.appending(path: "speech"))
        for (code, pack) in [
            ("zul", SpeechPack.nguni), ("sot", .sotho), ("ven", .north), ("yao", .omni), ("nya", .omni), ("swh", .omni),
        ] {
            let audio = try AudioProcessor.loadAudioAsFloatArray(
                fromPath: base.appending(path: "clips/\(code)0.wav").path)
            let out = try await model.recognize(SpeechWindow(audio, continuous: false), pack: pack)
            XCTAssertFalse(out.text.isEmpty)
            XCTAssertEqual(out.consumed, audio.count)
            if code == "zul" || code == "sot" {
                XCTAssertEqual(
                    out.text, try String(contentsOf: base.appending(path: "clips/\(code)0.txt"), encoding: .utf8))
            }
        }
        let writer = LocalWriter(root: base.appending(path: "ollama/models"))
        defer { writer.stop() }
        let engine = WritingEngine(writer: writer)
        let english = try await engine.english("Ngiyabonga kakhulu ngokungisiza.", language: "isiZulu")
        XCTAssertTrue(english.localizedCaseInsensitiveContains("thank"), english)
        let brief = try await engine.draft(
            DraftRequest(
                plan: .init(purpose: .builder, translate: false),
                text: "Make the recorder blue. Keep the drag gesture. Test that dragging still works.",
                context: "Pricing • Free", evidence: ""))
        XCTAssertTrue(brief.localizedCaseInsensitiveContains("drag"), brief)
        try brief.write(to: base.appending(path: "brief.txt"), atomically: true, encoding: .utf8)
    }
}
