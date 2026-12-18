import SwiftData
import SwiftUI
import WhisperKit
import XCTest

@testable import FlowVoice

final class WorkspaceTests: XCTestCase {
    func testSearchCombinesAppPinAndTextAndOrdersByDate() {
        let old = TranscriptionRecord(text: "Send a note", date: .distantPast, isPinned: true, appName: "Mail")
        let new = TranscriptionRecord(text: "New note", appName: "Notes")
        let rows = [old, new]
        XCTAssertEqual(HistoryFilter(query: " note ").matches(rows).map(\.id), [new.id, old.id])
        XCTAssertEqual(HistoryFilter(query: "mail").matches(rows).map(\.id), [old.id])
        XCTAssertTrue(HistoryFilter(source: "Notes", pinned: true).matches(rows).isEmpty)
        XCTAssertEqual(HistoryFilter(pinned: true).matches(rows).map(\.id), [old.id])
    }

    func testWeekUsesCalendarDaysIncludesTodayAndSkipsFailures() {
        let now = Date()
        let calendar = Calendar.current
        let rows = [
            TranscriptionRecord(text: "before this week", date: calendar.date(byAdding: .day, value: -7, to: now)!),
            TranscriptionRecord(text: "two words", date: calendar.date(byAdding: .day, value: -6, to: now)!),
            TranscriptionRecord(text: "today\nhas  three", date: now),
            TranscriptionRecord(text: "failed", date: now, status: .failed),
        ]
        XCTAssertEqual(WeekDay.counts(rows, now: now).map(\.words), [2, 0, 0, 0, 0, 0, 3])
        XCTAssertEqual(WeekDay.counts([], now: now).map(\.words), [0, 0, 0, 0, 0, 0, 0])
    }

    func testShortcutCollisionUsesBindingNotLabel() {
        var renamed = CustomHotkey.fnGlobe
        renamed.displayName = "Globe"
        XCTAssertTrue(renamed.conflicts(with: .default))
        XCTAssertFalse(renamed.conflicts(with: .leftControl))
    }

    @MainActor func testDictionaryPersistsAndHandlesLiteralPunctuation() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let dictionary = PersonalDictionary(directory: url)
        dictionary.addCorrection(spoken: "flow voice", corrected: "FlowVoice")
        dictionary.addCorrection(spoken: "c++", corrected: "$1")
        let restored = PersonalDictionary(directory: url)
        XCTAssertEqual(restored.applyCorrections(to: "Flow Voice, c++ and abc++."), "FlowVoice, $1 and abc++.")
        restored.removeCorrection(spoken: "C++")
        XCTAssertEqual(restored.applyCorrections(to: "c++"), "c++")
    }

    func testTenStylesAndSixAccents() {
        XCTAssertEqual(WaveformStyle.allCases.count, 10)
        XCTAssertEqual(WaveformAccent.presets.count, 6)
        XCTAssertEqual(Set(WaveformStyle.allCases.map(\.rawValue)).count, 10)
        XCTAssertEqual(Flow.duration(125.8), "02:05")
    }

    func testLocalExamplesMatchDictationOutput() {
        let formatter = TextFormatter()
        for example in CommandExample.all where !example.usesClaude {
            let phrase = [example.before, example.name, example.after].joined(separator: " ")
            XCTAssertEqual(formatter.format(phrase), example.result, example.name)
        }
        XCTAssertEqual(formatter.format("Keep this. Cancel that. Scratch that. New plan."), "Keep this. New plan.")
        XCTAssertEqual(formatter.format("The center will open."), "The center will open.")
        XCTAssertEqual(formatter.format("Notes start a new line Next step."), "Notes\nNext step.")
    }

    @MainActor func testHistoryCanStillFetchAfterLeavingSetupScope() async throws {
        func buildStore() throws -> HistoryStore {
            let container = try ModelContainer(
                for: TranscriptionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let store = HistoryStore(context: container.mainContext)
            store.add(text: "Keep me", duration: 1, wasEnhanced: false, status: .success, appName: nil)
            return store
        }
        let store = try buildStore()
        await Task.yield()
        XCTAssertEqual(store.fetchRecent(limit: 1).first?.text, "Keep me")
        store.clearAll()
        XCTAssertTrue(store.fetchAll().isEmpty)
    }

    @MainActor func testAppearanceUpgradeIsReversible() async throws {
        let domain = "FlowVoiceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = SettingsManager(defaults: defaults)
        XCTAssertNil(settings.previousLook)
        defaults.set("dotMatrix", forKey: "waveformStyle")
        defaults.set("#FF7A8A", forKey: "waveformAccentHex")
        let state = AppState(settings: settings)
        XCTAssertEqual(state.waveformStyle, .silk)
        XCTAssertEqual(state.waveformAccentHex, WaveformAccent.defaultHex)
        let previous = try XCTUnwrap(state.previousLook)
        state.waveformStyle = previous.style
        state.waveformAccentHex = previous.hex
        let reopened = AppState(settings: settings)
        XCTAssertEqual(reopened.waveformStyle, .dotMatrix)
        XCTAssertEqual(reopened.waveformAccentHex, "#FF7A8A")
        reopened.waveformStyle = .orb
        XCTAssertEqual(defaults.string(forKey: "waveformStyle"), "dotMatrix")
    }

    func testLocalSpeechFixture() async throws {
        guard ProcessInfo.processInfo.environment["FLOWVOICE_SPEECH_TEST"] == "1" else {
            throw XCTSkip("Opt in with FLOWVOICE_SPEECH_TEST=1 on a Mac with the Small model installed.")
        }
        _ = try XCTUnwrap(TranscriptionEngine.localFolder(for: .small))
        let engine = TranscriptionEngine()
        try await engine.loadModel(.small)
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let samples = try AudioProcessor.loadAudioAsFloatArray(
            fromPath: repo.appending(path: ".build/checkouts/WhisperKit/Tests/WhisperKitTests/Resources/jfk.wav").path)
        let raw = try await engine.transcribe(audioSamples: samples, language: "auto")
        XCTAssertTrue(raw.lowercased().contains("country"))
        XCTAssertTrue(raw.lowercased().contains("ask"))
        let empty = try await engine.transcribe(audioSamples: [])
        XCTAssertEqual(empty, "")
    }

    @MainActor func testNativeSurfaces() async throws {
        guard let folder = ProcessInfo.processInfo.environment["FLOWVOICE_SNAPSHOTS"] else {
            throw XCTSkip("Set FLOWVOICE_SNAPSHOTS to an output directory to render native SwiftUI views.")
        }
        _ = NSApplication.shared
        Flow.registerFont()
        XCTAssertNotNil(NSFont(name: "Geist-Regular", size: 14))
        let directory = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let dictionary = PersonalDictionary(directory: directory)
        dictionary.addCorrection(spoken: "flow voice", corrected: "FlowVoice")
        let domain = "FlowVoiceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("dotMatrix", forKey: "waveformStyle")
        defaults.set("#FF7A8A", forKey: "waveformAccentHex")
        let app = AppDelegate(dictionary: dictionary, settings: SettingsManager(defaults: defaults))
        let devices = Microphone.inputs()
        XCTAssertTrue(devices.allSatisfy { !$0.name.isEmpty && !$0.id.isEmpty })
        let state = app.appState
        state.isModelLoaded = true
        state.homeVisible = true
        state.displayName = "Maya"
        state.microphones = [Microphone(id: "sample", name: "MacBook Pro Microphone", device: 1, isDefault: true)]
        XCTAssertEqual(state.waveformStyle, .silk)
        let container = try ModelContainer(
            for: TranscriptionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = HistoryStore(context: container.mainContext)
        state.attachStore(store)
        let sample = store.add(
            text: "Thanks for sending the proposal through. Thursday at ten works perfectly for me.", duration: 10,
            wasEnhanced: false, status: .success, appName: "Mail")
        let note = store.add(
            text: "Idea for FlowVoice. Let the waveform change shape based on how you speak.", duration: 14,
            wasEnhanced: false, status: .success, appName: "Notes")
        store.togglePin(note)
        let message = store.add(
            text: "Hey team, the new onboarding flow is ready for review. Let’s aim to ship it by Friday.", duration: 9,
            wasEnhanced: false, status: .success, appName: "Slack")
        XCTAssertEqual(store.fetchRecent(limit: 2).map(\.id), [message.id, note.id])
        XCTAssertEqual(store.sinceLastWeek(now: Date()).count, 3)
        XCTAssertFalse(store.saveFailed)

        func render<V: View>(_ view: V, _ name: String, _ width: CGFloat = 1120, _ height: CGFloat = 748) async throws {
            let rect = NSRect(x: -12000, y: -12000, width: width, height: height)
            let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            window.contentView = host
            window.orderBack(nil)
            try await Task.sleep(for: .milliseconds(360))
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appendingPathComponent(name + ".png"))
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }

        for page in FlowPage.allCases {
            state.page = page
            try await render(WorkspaceView(app: app), page.rawValue)
        }
        state.settingsTab = .languages
        try await render(WorkspaceView(app: app), "Languages")
        state.settingsTab = .assistant
        try await render(WorkspaceView(app: app), "Assistant", 826, 590)
        state.page = .studio
        state.studio.tab = .memory
        try await render(WorkspaceView(app: app), "Memory")
        state.studio.tab = .workflows
        try await render(WorkspaceView(app: app), "Workflows", 826, 590)
        state.studio.tab = .create
        state.studio.purpose = .point
        try await render(WorkspaceView(app: app), "Point", 826, 590)
        state.studio.purpose = .dictate
        state.page = .settings
        state.settingsTab = .transcription
        try await render(WorkspaceView(app: app), "Transcription")
        state.settingsTab = .enhancement
        try await render(WorkspaceView(app: app), "Enhancement")
        state.page = .home
        try await render(WorkspaceView(app: app), "Compact", 826, 590)
        try await render(DockWidget(app: app), "Idle", 173, 64)
        try await render(SearchSheet(app: app).padding(25).background(Flow.paper).flowTheme(), "Search", 560, 535)
        try await render(
            TranscriptEditor(app: app, record: message).padding(25).background(Flow.paper).flowTheme(), "Editor", 570,
            390)
        try await render(MenuBarView(app: app), "Menu", 314, 497)
        message.original = "Ngiyabonga kakhulu ngokungisiza."
        message.spokenLanguage = "zu"
        message.english = "Thank you very much for your help."
        try await render(
            TranscriptEditor(app: app, record: message).padding(25).background(Flow.paper).flowTheme(), "English", 658,
            478)
        message.original = nil
        message.english = nil
        state.isDockExpanded = true
        try await render(DockWidget(app: app), "Recents", 362, 352)
        state.recordingState = .recording
        state.statusMessage = "Listening"
        state.recordingStartTime = Date()
        state.currentTranscript = "The new FlowVoice window is ready."
        state.audioLevel = 0.76
        try await render(DockWidget(app: app), "Recording", 272, 78)
        var draft = TranscriptDraft(id: UUID(), date: Date(), language: "en", model: .small)
        draft.parts = [
            .init(end: SpeechWindow.rate * 4, text: "We’ve scheduled the design review for Friday morning."),
            .init(
                end: SpeechWindow.rate * 9,
                text: "I’ll bring the notes from yesterday and the latest version of the prototype."),
            .init(end: SpeechWindow.rate * 14, text: "Please make sure everyone has a copy before the call."),
            .init(end: SpeechWindow.rate * 18, text: "The new FlowVoice window is ready."),
        ]
        state.liveDraft = draft
        state.capturedSamples = draft.cursor + SpeechWindow.rate
        state.recordingStartTime = Date().addingTimeInterval(-19)
        try await render(WorkspaceView(app: app), "Listening")
        try await render(WorkspaceView(app: app), "LiveCompact", 778, 560)
        draft.plan = SessionPlan(purpose: .meeting, translate: false)
        state.studio.live.update(draft, facts: [])
        state.liveDraft = draft
        try await render(WorkspaceView(app: app), "Meeting")
        state.reset()
        state.recoverable = [InterruptedRecording(draft: draft, samples: draft.cursor + 7 * SpeechWindow.rate)]
        try await render(WorkspaceView(app: app), "Recovery")
        state.recoverable = []
        state.reset()
        state.page = .history
        store.updateText(sample, to: "Updated")
        XCTAssertEqual(store.search("Updated").first?.id, sample.id)
        store.delete(sample)
        XCTAssertEqual(store.totalCount(), 2)
        store.clearAll()
        XCTAssertTrue(store.fetchAll().isEmpty)
        try await render(WorkspaceView(app: app), "EmptyHistory")
        state.historyStore = nil
    }
}
