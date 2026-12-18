import AVFoundation
import Cocoa
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import os.log

/// File-based logger for debugging (NSLog is invisible when launched from Finder)
enum FlowLog {
    private static let logFile: URL = {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/FlowVoice.log")
        // Truncate on launch
        try? "".write(to: url, atomically: true, encoding: .utf8)
        return url
    }()

    static func log(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)\n"
        NSLog("[FlowVoice] %@", message)
        if let data = line.data(using: .utf8),
            let handle = try? FileHandle(forWritingTo: logFile)
        {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    // Core state
    let appState: AppState
    let modelManager = ModelManager()
    let personalDictionary: PersonalDictionary

    // Engines
    private let audioEngine: RecordingInput
    private let liveDecoder: SpeechDecoder
    private let transcriptionEngine = TranscriptionEngine()
    private let textInserter = TextInserter()
    private let contextDetector = ContextDetector()
    private let hotkeyManager = HotkeyManager()
    private lazy var textEnhancer: TextEnhancer = TextEnhancer(client: claudeClient)
    private let textFormatter = TextFormatter()
    private let claudeClient = ClaudeAPIClient()

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let dockWidget = DockWidgetController()
    private var window: NSWindow?
    private var recordingTarget: NSRunningApplication?
    private var selectedText: String?
    private let journal: RecordingJournal
    private var capture: RecordingAudio?
    private var pointTask: Task<Void, Never>?
    private var cursorTask: Task<Void, Never>?
    private var captureMonitor: Task<Void, Never>?
    private var streamingTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?

    override convenience init() {
        self.init(dictionary: PersonalDictionary())
    }

    init(
        dictionary: PersonalDictionary, settings: SettingsManager = .shared,
        journal: RecordingJournal = RecordingJournal(),
        input: RecordingInput = AudioEngine(), decoder: SpeechDecoder? = nil
    ) {
        self.audioEngine = input
        self.liveDecoder = decoder ?? transcriptionEngine
        self.journal = journal
        appState = AppState(settings: settings)
        personalDictionary = dictionary
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Flow.registerFont()
        FlowLog.log("FlowVoice starting")
        FlowLog.log("Geist available: \(NSFont(name: "Geist-Regular", size: 14) != nil)")
        do {
            let container = try ModelContainer(for: TranscriptionRecord.self)
            let store = HistoryStore(context: container.mainContext)
            HistoryMigrator.migrateIfNeeded(store: store)
            appState.attachStore(store)
        } catch {
            FlowLog.log("History store unavailable: \(error.localizedDescription)")
        }
        refreshDrafts()
        setupMenuBar()
        setupHotkeys()
        refreshMicrophones()
        audioEngine.onAudioLevel = { [weak self] level in
            guard let self, self.appState.isRecording else { return }
            self.appState.audioLevel = level
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(trackFocus(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        remember(NSWorkspace.shared.frontmostApplication)
        dockWidget.attach(to: self)
        changeModel(to: SettingsManager.shared.selectedModel)
        open(.home)
        FlowLog.log("Workspace visible: \(window?.isVisible == true), history ready: \(appState.historyStore != nil)")
        Task {
            let authorized = await AudioEngine.requestMicrophonePermission()
            FlowLog.log("Microphone authorized: \(authorized)")
            if !authorized {
                notify("Enable microphone access in Settings to record.")
            } else if !AXIsProcessTrusted() {
                notify("Enable Accessibility in Settings for hotkeys and insertion.")
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager.stop()
        pointTask?.cancel()
        cursorTask?.cancel()
        appState.studio.liveTask?.cancel()
        appState.studio.writer.stop()
        streamingTask?.cancel()
        captureMonitor?.cancel()
        if audioEngine.isRunning || capture != nil { _ = audioEngine.stopRecording() }
        capture?.finish()
        capture?.flush()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        open(appState.page)
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { dockWidget.update() }
    func applicationDidBecomeActive(_ notification: Notification) { refreshMicrophones() }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        appState.homeVisible = window?.occlusionState.contains(.visible) == true
    }

    func open(_ page: FlowPage) {
        closePopover()
        expandDock(false)
        appState.sheet = nil
        appState.page = page
        if window == nil {
            let view = WorkspaceView(app: self)
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []
            let bounds = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let rect = NSRect(x: 0, y: 0, width: min(1120, bounds.width - 52), height: min(748, bounds.height - 104))
            let panel = NSWindow(
                contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            panel.title = "FlowVoice"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.appearance = NSAppearance(named: .aqua)
            panel.backgroundColor = NSColor(Flow.paper)
            panel.contentViewController = host
            panel.contentMinSize = NSSize(width: 778, height: 560)
            panel.setContentSize(rect.size)
            panel.center()
            panel.setFrameAutosaveName("FlowVoiceWorkspace")
            window = panel
            panel.delegate = self
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        appState.homeVisible = window?.isVisible == true
        NSApp.activate(ignoringOtherApps: true)
    }

    func settings(_ tab: SettingsTab) {
        appState.settingsTab = tab
        open(.settings)
    }

    func search() {
        guard !appState.isShortcutCapture else { return }
        open(appState.page)
        appState.sheet = .search
    }

    func edit(_ record: TranscriptionRecord) {
        open(.history)
        appState.sheet = .record(record)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text, forType: .string) { notify("Copied to clipboard") }
    }

    func notify(_ text: String) {
        noticeTask?.cancel()
        appState.notice = text
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.appState.notice = nil }
        }
    }

    @objc private func trackFocus(_ note: Notification) {
        remember(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    private func remember(_ application: NSRunningApplication?) {
        if let application, application.activationPolicy == .regular,
            application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
            appState.previousApplication = application
        }
    }

    var insertTarget: NSRunningApplication? {
        guard let previous = appState.previousApplication, !previous.isTerminated else { return nil }
        return previous
    }

    func reinsert(_ value: String, into target: NSRunningApplication) {
        guard !target.isTerminated, AXIsProcessTrusted() else {
            notify("Check Accessibility access or copy the text instead.")
            return
        }
        appState.sheet = nil
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            _ = target.activate()
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(40))
                if target.isActive {
                    textInserter.insertText(value, into: target)
                    return
                }
            }
            notify("Couldn’t focus the destination. Your text is still in History.")
        }
    }

    func refreshMicrophones() {
        appState.microphones = Microphone.inputs()
        if !appState.microphoneUID.isEmpty && !appState.microphones.contains(where: { $0.id == appState.microphoneUID })
        {
            appState.microphoneUID = ""
            notify("Selected microphone disconnected. Using the system default.")
        }
    }

    func saveRecorderFrame(_ frame: NSRect) {
        appState.recorderCenter = RecorderPlacement.anchor(
            frame: frame,
            expanded: appState.isDockExpanded && appState.recordingState == .idle, opensBelow: appState.dockOpensBelow)
        dockWidget.update()
    }
    func recenterRecorder() {
        appState.recorderCenter = nil
        dockWidget.update()
    }
    func expandDock(_ expanded: Bool) {
        appState.isDockExpanded = expanded
        dockWidget.update()
    }
    func showWidget(_ visible: Bool) {
        appState.showDock = visible
        expandDock(false)
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            let renderer = ImageRenderer(content: FlowMark(size: 19).foregroundStyle(.black))
            renderer.scale = 2
            button.image =
                renderer.nsImage ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "FlowVoice")
            button.image?.isTemplate = true
            button.setAccessibilityLabel("FlowVoice")
            button.action = #selector(togglePopover)
            button.target = self
        }
        popover = NSPopover()
        popover?.behavior = .transient
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            closePopover()
            return
        }
        let host = NSHostingController(rootView: MenuBarView(app: self))
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
    func closePopover() { popover?.performClose(nil) }

    private func setupHotkeys() {
        hotkeyManager.setPTTHotkey(appState.holdKey)
        hotkeyManager.setToggleHotkey(appState.tapKey)
        hotkeyManager.onRecordingStart = { [weak self] in self?.startDictation() }
        hotkeyManager.onRecordingStop = { [weak self] in self?.finishRecording() }
        hotkeyManager.onMark = { [weak self] in self?.capturePoint() }
        hotkeyManager.onCancel = { [weak self] in self?.cancelRecording() }
        hotkeyManager.onCommandModeStart = { [weak self] in self?.startCommandMode() }
        hotkeyManager.onCommandModeStop = { [weak self] in self?.finishRecording() }
        hotkeyManager.start()
    }
    func captureKeys(_ active: Bool) {
        appState.isShortcutCapture = active
        active ? hotkeyManager.pause() : hotkeyManager.resume()
    }
    func setKeys(hold: CustomHotkey, tap: CustomHotkey) {
        guard !hold.conflicts(with: tap), !appState.isRecording else { return }
        appState.holdKey = hold
        appState.tapKey = tap
        SettingsManager.shared.customHotkey = hold
        SettingsManager.shared.toggleHotkey = tap
        hotkeyManager.setPTTHotkey(hold)
        hotkeyManager.setToggleHotkey(tap)
    }

    func changeModel(to model: WhisperModel) {
        guard !appState.isModelDownloading, appState.recordingState == .idle else { return }
        appState.selectedModel = model
        appState.isModelLoaded = false
        appState.isModelDownloading = true
        appState.modelError = nil
        appState.statusMessage = "Loading Whisper \(model.title)…"
        let previous = streamingTask
        Task {
            await previous?.value
            let engine = transcriptionEngine
            do {
                try await Task.detached { try await engine.loadModel(model) }.value
                appState.isModelLoaded = true
                appState.statusMessage = "Ready"
                SettingsManager.shared.selectedModel = model
                modelManager.markModelDownloaded(model)
                FlowLog.log("Whisper \(model.rawValue) ready")
            } catch {
                appState.modelError = error.localizedDescription
                appState.statusMessage = "Model unavailable"
                FlowLog.log("Model load failed: \(error.localizedDescription)")
            }
            appState.isModelDownloading = false
        }
    }

    // A cancelled worker must release Whisper before the next session can decode.
    func startDictation() { start(mode: .dictation) }

    private func startCommandMode() {
        if appState.studio.region.missing(appState.language) {
            hotkeyManager.syncRecording(appState.isRecording)
            settings(.languages)
            return
        }
        if appState.isRecording && appState.dictationMode == .dictation {
            // A late C press must never throw away a conversation.
            if appState.protectDraft || (appState.liveDraft?.cursor ?? 0) > 0 {
                hotkeyManager.syncRecording(true)
                return
            }
            cancelRecording()
        }
        guard appState.canRecord else {
            hotkeyManager.syncRecording(false)
            return
        }
        guard !SettingsManager.shared.claudeAPIKey.isEmpty else {
            showError("Add a Claude API key in Settings to edit selected text.")
            return
        }
        // Cancelling push-to-talk clears the hotkey state. Restore it before
        // the synthetic copy event and abandon the edit if the key is released.
        hotkeyManager.syncRecording(true, command: true)
        let target = NSWorkspace.shared.frontmostApplication
        let selection = textInserter.getSelectedTextSync()
        guard hotkeyManager.commandIsHeld else { return }
        guard target?.isActive == true, let value = selection, !value.isEmpty else {
            showError("Select text before using a voice command.")
            return
        }
        selectedText = value
        start(mode: .command)
    }

    private func start(mode: DictationMode) {
        let front = NSWorkspace.shared.frontmostApplication
        let target = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        beginRecording(mode: mode, target: target)
    }

    func beginRecording(mode: DictationMode, target: NSRunningApplication?) {
        if appState.hasError { dismissError() }
        guard appState.canRecord else {
            hotkeyManager.syncRecording(false)
            if !appState.isModelLoaded { notify(appState.statusMessage) }
            return
        }
        let studio = appState.studio
        if studio.region.missing(appState.language) {
            hotkeyManager.syncRecording(false)
            settings(.languages)
            notify("Install the speech pack for \(Flow.languageName(appState.language)) first.")
            return
        }
        if mode == .dictation && studio.purpose == .workflow && studio.recipe == nil {
            hotkeyManager.syncRecording(false)
            studio.tab = .workflows
            open(.studio)
            return
        }
        recordingTarget = target
        var session: (TranscriptDraft, RecordingAudio)?
        do {
            if mode == .dictation {
                session = try journal.begin(
                    language: appState.language, model: appState.selectedModel, plan: studio.plan)
            }
            try audioEngine.startRecording(microphoneUID: appState.microphoneUID, recording: session?.1)
        } catch {
            if let (draft, audio) = session {
                audio.finish()
                audio.flush()
                try? journal.discard(draft.id)
            }
            showError(error.localizedDescription)
            return
        }
        appState.dictationMode = mode
        appState.recordingStartTime = Date()
        appState.currentTranscript = ""
        appState.recordingState = .recording
        appState.statusMessage = mode == .command ? "Listening for command" : "Listening"
        hotkeyManager.syncRecording(true, command: mode == .command)
        statusItem?.button?.contentTintColor = .systemOrange
        expandDock(false)
        if let (draft, audio) = session {
            capture = audio
            studio.points = []
            studio.live = MeetingNotes(goal: studio.meetingGoal)
            studio.liveWarning = false
            studio.lastAnalysis = 0
            studio.lastMeetingPart = 0
            studio.english = EnglishProgress()
            if draft.plan?.purpose == .point {
                hotkeyManager.canMark = true
                studio.pointerTrail = []
                cursorTask = Task { [weak self] in
                    while !Task.isCancelled {
                        guard let self, self.capture === audio else { return }
                        studio.pointerTrail = Array(studio.pointerTrail.suffix(14)) + [NSEvent.mouseLocation]
                        try? await Task.sleep(for: .milliseconds(90))
                    }
                }
            }
            startWorker(draft, live: audio)
            captureMonitor = Task { [weak self] in
                var lastWrite = ProcessInfo.processInfo.systemUptime
                var lastSample = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled, let self, self.capture === audio, self.appState.isRecording else { return }
                    let state = audio.snapshot
                    self.appState.capturedSamples = state.count
                    let now = ProcessInfo.processInfo.systemUptime
                    if state.count != lastSample {
                        lastWrite = now
                        lastSample = state.count
                    }
                    if state.failed || state.interrupted || !self.audioEngine.isRunning || now - lastWrite > 6 {
                        self.interruptCapture(state.failed ? .storage : .interrupted)
                        return
                    }
                }
            }
        }
    }

    func capturePoint() {
        let studio = appState.studio
        guard let draft = appState.liveDraft, draft.plan?.purpose == .point, let capture,
            appState.isRecording, !studio.marking
        else { return }
        guard studio.points.count < 12 else {
            notify("12 marks saved for this review.")
            return
        }
        let sample = capture.snapshot.count
        let path = studio.pointerTrail
        studio.marking = true
        pointTask = Task {
            defer { studio.marking = false }
            do {
                let frame = try await PointFrame.capture(number: studio.points.count + 1, sample: sample, trail: path)
                guard !Task.isCancelled, appState.liveDraft?.id == draft.id else { return }
                try journal.storeMark(frame, draft: draft.id)
                studio.points.append(frame)
                appState.statusMessage = "Listening · \(studio.points.count) marked"
                NSSound(named: "Tink")?.play()
            } catch {
                if !Task.isCancelled { notify(StudioError.capture.localizedDescription) }
            }
        }
    }

    private func stopCapture() -> [Float] {
        appState.studio.liveTask?.cancel()
        appState.studio.liveTask = nil
        cursorTask?.cancel()
        hotkeyManager.canMark = false
        appState.studio.pointerTrail = []
        captureMonitor?.cancel()
        captureMonitor = nil
        let command = audioEngine.stopRecording()
        capture?.finish()
        capture = nil
        hotkeyManager.syncRecording(false)
        statusItem?.button?.contentTintColor = nil
        appState.audioLevel = 0
        return command
    }

    func cancelRecording() {
        guard appState.isRecording else { return }
        if appState.protectDraft || !appState.studio.points.isEmpty {
            interruptCapture(nil)
            return
        }
        let draft = appState.liveDraft
        let audio = capture
        let previous = streamingTask
        previous?.cancel()
        _ = stopCapture()
        resetSession()
        if let draft {
            Task {
                await previous?.value
                audio?.flush()
                removeDraft(draft.id)
            }
        }
    }

    /// Keep the audio and saved text if the mic stops or a long recording is cancelled.
    private func interruptCapture(_ failure: RecordingFailure?) {
        let processing = streamingTask
        let audio = capture
        processing?.cancel()
        _ = stopCapture()
        appState.recordingState = .transcribing
        appState.statusMessage = "Saving draft…"
        dockWidget.update()
        Task {
            await processing?.value
            audio?.flush()
            resetSession()
            refreshDrafts()
            if let failure {
                showError(failure.localizedDescription)
            } else {
                notify("Draft kept on this Mac. Finish or discard it on Home.")
            }
        }
    }

    func finishRecording() {
        guard appState.isRecording else { return }
        let command = appState.dictationMode == .command
        let samples = stopCapture()
        appState.recordingState = .transcribing
        appState.statusMessage = command ? "Transcribing command…" : "Finishing transcript…"
        dockWidget.update()
        // The running worker sees EOF and drains only its remaining audio.
        if command { finishCommand(samples) }
    }

    func retry(_ item: InterruptedRecording) {
        guard appState.canRecord, appState.recoverable.contains(where: { $0.id == item.id }) else { return }
        if appState.studio.region.missing(item.draft.language) {
            settings(.languages)
            notify("Install the speech pack for \(Flow.languageName(item.draft.language)) to retry.")
            return
        }
        appState.studio.live = MeetingNotes()
        appState.studio.points = (try? journal.marks(item.draft)) ?? []
        appState.studio.english = journal.english(item.draft)
        open(.home)
        recordingTarget = nil
        appState.isRecovering = true
        appState.recordingState = .transcribing
        appState.statusMessage = "Recovering transcript…"
        appState.capturedSamples = item.samples
        dockWidget.update()
        startWorker(item.draft, recorded: item.samples)
    }

    private func startWorker(_ draft: TranscriptDraft, live: RecordingAudio? = nil, recorded: Int = 0) {
        let previous = streamingTask
        let worker = LiveTranscriber(journal: journal, decoder: liveDecoder)
        appState.liveDraft = draft
        streamingTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                let value = try await worker.run(draft, live: live, recorded: recorded) { [weak self] updated, count in
                    self?.showProgress(updated, count: count)
                }
                try Task.checkCancellation()
                guard appState.liveDraft?.id == draft.id else { return }
                guard value.missing == 0 else { throw RecordingFailure.gaps }
                guard !value.text.isEmpty else { throw RecordingFailure.noWords }
                try await saveTranscript(value)
            } catch {
                guard !Task.isCancelled, appState.liveDraft?.id == draft.id else { return }
                if appState.isRecording { _ = stopCapture() }
                live?.flush()
                resetSession()
                refreshDrafts()
                showError(error.localizedDescription)
            }
        }
    }

    private func showProgress(_ draft: TranscriptDraft, count: Int) {
        guard !Task.isCancelled, appState.liveDraft?.id == draft.id else { return }
        appState.liveDraft = draft
        if let plan = draft.plan, plan.purpose == .meeting {
            let studio = appState.studio
            let facts =
                studio.library.memory ? studio.library.projects.first { $0.id == plan.project }?.current ?? [] : []
            studio.live.update(draft, facts: facts)
        }
        advanceAssistant(draft, journal: journal)
        appState.capturedSamples = max(appState.capturedSamples, count)
        if let index = draft.parts.indices.last, draft.parts[index].text != "" {
            appState.currentTranscript = draft.phrase(at: index)
        }
    }
    private var context: DictationContext {
        let current =
            recordingTarget?.isActive == true && SettingsManager.shared.contextAwareFormatting
            ? contextDetector.detectCurrentApp() : AppContext(name: "Text field", bundleID: "", category: .other)
        return DictationContext(
            appName: current.name, appBundleID: current.bundleID, appCategory: current.category,
            personalDictionary: personalDictionary.entries)
    }

    private func saveTranscript(_ incoming: TranscriptDraft) async throws {
        var draft = incoming
        let studio = appState.studio
        let original = draft.text
        if let plan = draft.plan, !draft.isConversation && !appState.isRecovering {
            draft.plan = studio.session(plan, for: original)
        }
        let plan = draft.plan
        let creative = plan.map { $0.purpose != .dictate } ?? false
        let translating = plan?.translate == true && draft.language != "en"
        if plan?.purpose == .point { await pointTask?.value }
        let frames = try journal.marks(draft)
        // Conversational speech can include phrases such as "scratch that" or
        // "never mind". Never let the command formatter cut a meeting short.
        let verbatim =
            (draft.isConversation && appState.preserveConversation) || appState.isRecovering
            || creative || translating || SpeechPack.pack(draft.language) != nil
            || ["sw", "af"].contains(draft.language)
        var text = verbatim ? original : textFormatter.format(personalDictionary.applyCorrections(to: original))
        if text.isEmpty { text = original }
        let settings = SettingsManager.shared
        var enhanced = false
        if !verbatim && settings.enhancementEnabled && !settings.claudeAPIKey.isEmpty {
            claudeClient.apiKey = settings.claudeAPIKey
            appState.recordingState = .enhancing
            appState.statusMessage = "Enhancing…"
            if let result = try? await textEnhancer.enhance(rawTranscript: text, context: context), !result.isEmpty {
                text = result
                enhanced = true
            }
        }

        try Task.checkCancellation()
        guard let history = appState.historyStore else { throw RecordingFailure.history }
        let destination = recordingTarget
        let reviewFirst = translating && studio.library.reviewExperimental && ["ny", "yao"].contains(draft.language)
        let shouldInsert =
            destination?.isActive == true && AXIsProcessTrusted() && !appState.isRecovering && !creative && !reviewFirst
        let record = try history.saveRecording(
            draft, text: text, enhanced: enhanced,
            source: shouldInsert ? destination?.localizedName ?? "FlowVoice" : "FlowVoice", frames: frames,
            progress: studio.english)
        // Persist the source before asking a writing model to do anything.
        removeDraft(draft.id)
        if let plan, creative || translating {
            let request = makeRequest(record: record, plan: plan, live: studio.live)
            if creative { try? history.saveResult(request.outline, for: draft.id, english: false, outline: true) }
            if let target = destination, shouldInsert, translating, !draft.isConversation {
                appState.recordingState = .enhancing
                appState.statusMessage = "Translating locally…"
                let focused = focusedField(target)
                await generate(record, request: request, translate: true, compose: false)
                guard !Task.isCancelled else { return }
                let safe = target.isActive && focused != nil && focusedField(target) == focused
                guard let current = try? history.recording(draft.id) else {
                    resetSession()
                    return
                }
                let result = current.english
                deliver(result ?? original, to: result != nil && safe ? target : nil, showRecent: true)
                if result == nil { notify("Original saved. Retry English from History.") }
                return
            }
            deliver(text, to: nil, showRecent: true)
            if (creative || reviewFirst) && !appState.isRecovering { edit(record) }
            Task { await generate(record, request: request, translate: translating, compose: creative) }
            return
        }
        deliver(text, to: shouldInsert ? destination : nil, showRecent: true)
    }

    private func finishCommand(_ samples: [Float]) {
        guard let selection = selectedText, !samples.isEmpty else {
            showError("No audio captured. Check your input.")
            return
        }
        let previous = streamingTask
        Task {
            await previous?.value
            do {
                let command = try await transcriptionEngine.transcribe(
                    audioSamples: samples, language: appState.language)
                guard !command.isEmpty else { throw RecordingFailure.noWords }
                claudeClient.apiKey = SettingsManager.shared.claudeAPIKey
                appState.recordingState = .enhancing
                appState.statusMessage = "Applying edit…"
                let edit = try await textEnhancer.executeCommand(
                    command: command, selectedText: selection, context: context)
                guard !edit.isEmpty else {
                    showError("Nothing to insert.")
                    return
                }
                if let target = recordingTarget, target.isActive, AXIsProcessTrusted() {
                    deliver(edit, to: target, showRecent: false)
                } else {
                    appState.historyStore?.add(
                        text: edit, duration: Double(samples.count) / Double(SpeechWindow.rate),
                        wasEnhanced: true, status: .success, appName: "FlowVoice")
                    if appState.historyStore == nil || appState.historyStore?.saveFailed == true {
                        copy(edit)
                        resetSession()
                    } else {
                        deliver(edit, to: nil, showRecent: false)
                    }
                }
            } catch { showError(error.localizedDescription) }
        }
    }

    private func deliver(_ text: String, to target: NSRunningApplication?, showRecent: Bool) {
        appState.recordingState = .inserting
        appState.currentTranscript = text
        if let target {
            textInserter.insertText(text, into: target)
            appState.statusMessage = "Sent to \(target.localizedName ?? "app")"
        } else {
            appState.statusMessage = "Saved to history"
            notify(appState.statusMessage)
        }
        let reveal =
            showRecent && appState.showDock && !(appState.homeVisible && NSApp.isActive && appState.page == .home)
        dockWidget.update()
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.resetSession()
            if reveal { self.expandDock(true) }
        }
    }

    func refreshDrafts() {
        do {
            var pending: [InterruptedRecording] = []
            for item in try journal.pending() where item.id != appState.liveDraft?.id {
                if (try? appState.historyStore?.containsRecording(item.id)) == true {
                    // A previous process may have exited between saving history and cleanup.
                    // A cleanup error on one saved item must not hide other drafts.
                    removeDraft(item.id)
                } else {
                    pending.append(item)
                }
            }
            appState.recoverable = pending
        } catch { notify("Couldn’t read or clean up recording drafts.") }
    }

    func discardRecording(_ item: InterruptedRecording) {
        guard item.id != appState.liveDraft?.id else { return }
        removeDraft(item.id)
    }

    private func removeDraft(_ id: UUID) {
        do {
            try journal.discard(id)
            appState.recoverable.removeAll { $0.id == id }
        } catch {
            notify("Couldn’t remove the temporary recording. Check the recovery folder.")
        }
    }

    func exportRecording(_ item: InterruptedRecording) {
        let save = NSSavePanel()
        save.allowedContentTypes = [.wav]
        save.nameFieldStringValue = "FlowVoice recording.wav"
        guard save.runModal() == .OK, let url = save.url else { return }
        let journal = journal
        Task {
            do {
                try await Task.detached { try journal.export(item, to: url) }.value
                notify("Recording exported")
            } catch { notify("Couldn’t export the audio. The draft is still on this Mac.") }
        }
    }

    private func showError(_ message: String) {
        feedbackTask?.cancel()
        hotkeyManager.syncRecording(false)
        statusItem?.button?.contentTintColor = nil
        appState.recordingState = .error
        appState.errorMessage = message
        appState.statusMessage = message
        dockWidget.update()
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.dismissError() }
        }
    }
    func dismissError() {
        guard appState.hasError else { return }
        feedbackTask?.cancel()
        resetSession()
    }
    private func resetSession() {
        selectedText = nil
        recordingTarget = nil
        pointTask?.cancel()
        if let plan = appState.liveDraft?.plan, plan.purpose != .dictate { appState.studio.purpose = .dictate }
        appState.studio.english = EnglishProgress()
        appState.studio.points = []
        appState.studio.live = MeetingNotes()
        appState.reset()
        hotkeyManager.syncRecording(false)
        statusItem?.button?.contentTintColor = nil
        dockWidget.update()
    }
}
