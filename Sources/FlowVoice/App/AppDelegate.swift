import Cocoa
import SwiftUI
import AVFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Core state
    let appState = AppState()
    let modelManager = ModelManager()
    let personalDictionary = PersonalDictionary()

    // Engines
    private let audioEngine = AudioEngine()
    private let transcriptionEngine = TranscriptionEngine()
    private let textInserter = TextInserter()
    private let contextDetector = ContextDetector()
    private let hotkeyManager = HotkeyManager()
    private lazy var textEnhancer: TextEnhancer = TextEnhancer(client: claudeClient)
    private let claudeClient = ClaudeAPIClient()

    // UI
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let floatingPanel = FloatingPanelController()
    private var settingsWindow: NSWindow?

    // State for command mode
    private var selectedTextBeforeCommand: String?
    private var streamingTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupClaudeClient()
        setupMenuBar()
        setupHotkeys()

        // Load the saved model & sync activation mode from settings
        appState.activationMode = SettingsManager.shared.activationMode

        Task {
            await loadSelectedModel()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager.stop()
        streamingTask?.cancel()
    }

    // MARK: - Setup

    private func setupClaudeClient() {
        claudeClient.apiKey = SettingsManager.shared.claudeAPIKey
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "FlowVoice")
            button.action = #selector(togglePopover)
            button.target = self
        }

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 260, height: 350)
        popover.contentViewController = makeMenuBarHostingController()
        self.popover = popover
    }

    private func makeMenuBarHostingController() -> NSHostingController<MenuBarView> {
        NSHostingController(
            rootView: MenuBarView(
                appState: appState,
                modelManager: modelManager,
                onOpenSettings: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.openSettings()
                },
                onQuit: {
                    NSApplication.shared.terminate(nil)
                }
            )
        )
    }

    private func setupHotkeys() {
        hotkeyManager.setActivationMode(SettingsManager.shared.activationMode)

        hotkeyManager.onRecordingStart = { [weak self] in
            self?.startDictation()
        }

        hotkeyManager.onRecordingStop = { [weak self] in
            self?.stopDictation()
        }

        hotkeyManager.onCommandModeStart = { [weak self] in
            self?.startCommandMode()
        }

        hotkeyManager.onCommandModeStop = { [weak self] in
            self?.stopCommandMode()
        }

        hotkeyManager.start()
    }

    // MARK: - Model Loading

    func loadSelectedModel() async {
        let model = SettingsManager.shared.selectedModel
        appState.selectedModel = model
        appState.isModelLoaded = false
        appState.isModelDownloading = true
        appState.statusMessage = "Loading \(model.displayName)..."

        do {
            try await transcriptionEngine.loadModel(model)
            appState.isModelLoaded = true
            appState.statusMessage = "Ready"
            modelManager.downloadedModels.insert(model.rawValue)
        } catch {
            appState.statusMessage = "Model load failed: \(error.localizedDescription)"
            print("Failed to load model: \(error)")
        }

        appState.isModelDownloading = false
    }

    func changeModel(to model: WhisperModel) {
        SettingsManager.shared.selectedModel = model
        Task {
            await loadSelectedModel()
        }
    }

    // MARK: - Dictation Flow

    private func startDictation() {
        guard appState.recordingState == .idle else { return }
        guard appState.isModelLoaded else {
            appState.statusMessage = "No model loaded. Open Settings to select one."
            return
        }

        appState.dictationMode = .dictation
        appState.recordingState = .recording
        appState.currentTranscript = ""
        appState.enhancedText = ""

        floatingPanel.show(appState: appState)

        do {
            try audioEngine.startRecording()
            appState.statusMessage = "Listening..."
            startStreamingPreview()
        } catch {
            appState.recordingState = .idle
            appState.statusMessage = "Mic error: \(error.localizedDescription)"
            print("Failed to start recording: \(error)")
        }
    }

    private func stopDictation() {
        guard appState.recordingState == .recording else { return }

        streamingTask?.cancel()
        streamingTask = nil

        let audioSamples = audioEngine.stopRecording()

        guard !audioSamples.isEmpty else {
            appState.reset()
            floatingPanel.hide()
            return
        }

        Task {
            await processDictation(audioSamples: audioSamples)
        }
    }

    private func processDictation(audioSamples: [Float]) async {
        // Step 1: Transcribe
        appState.recordingState = .transcribing
        appState.statusMessage = "Transcribing..."

        do {
            let language = SettingsManager.shared.language
            let rawTranscript = try await transcriptionEngine.transcribe(
                audioSamples: audioSamples,
                language: language == "auto" ? "en" : language
            )

            guard !rawTranscript.isEmpty else {
                appState.statusMessage = "No speech detected"
                try? await Task.sleep(for: .seconds(1))
                appState.reset()
                floatingPanel.hide()
                return
            }

            // Apply personal dictionary corrections
            let correctedTranscript = personalDictionary.applyCorrections(to: rawTranscript)
            appState.currentTranscript = correctedTranscript

            // Step 2: Enhance (if enabled and API key is set)
            let finalText: String

            // Refresh API key in case user changed it in settings
            claudeClient.apiKey = SettingsManager.shared.claudeAPIKey

            if SettingsManager.shared.enhancementEnabled && !SettingsManager.shared.claudeAPIKey.isEmpty {
                appState.recordingState = .enhancing
                appState.statusMessage = "Enhancing..."

                let appContext = contextDetector.detectCurrentApp()
                let context = DictationContext(
                    appName: appContext.name,
                    appBundleID: appContext.bundleID,
                    appCategory: appContext.category,
                    personalDictionary: personalDictionary.entries
                )

                do {
                    finalText = try await textEnhancer.enhance(
                        rawTranscript: correctedTranscript,
                        context: context
                    )
                } catch {
                    // Fall back to raw transcript on enhancement failure
                    print("Enhancement failed, using raw transcript: \(error)")
                    finalText = correctedTranscript
                }
            } else {
                finalText = correctedTranscript
            }

            appState.enhancedText = finalText

            // Step 3: Insert
            appState.recordingState = .inserting
            appState.statusMessage = "Inserting..."

            textInserter.insertText(finalText)

            appState.statusMessage = "Done"
            try? await Task.sleep(for: .milliseconds(500))

        } catch {
            appState.statusMessage = "Error: \(error.localizedDescription)"
            print("Dictation error: \(error)")
            try? await Task.sleep(for: .seconds(2))
        }

        appState.reset()
        floatingPanel.hide()
    }

    // MARK: - Command Mode

    private func startCommandMode() {
        guard appState.recordingState == .idle else { return }
        guard appState.isModelLoaded else {
            appState.statusMessage = "No model loaded."
            return
        }

        // Grab currently selected text via Cmd+C simulation
        selectedTextBeforeCommand = textInserter.getSelectedTextSync()

        guard let selected = selectedTextBeforeCommand, !selected.isEmpty else {
            appState.statusMessage = "Select text first, then use Command Mode"
            Task {
                try? await Task.sleep(for: .seconds(2))
                if appState.recordingState == .idle {
                    appState.statusMessage = "Ready"
                }
            }
            return
        }

        appState.dictationMode = .command
        appState.recordingState = .recording
        appState.currentTranscript = ""

        floatingPanel.show(appState: appState)

        do {
            try audioEngine.startRecording()
            appState.statusMessage = "Listening for command..."
        } catch {
            appState.recordingState = .idle
            appState.dictationMode = .dictation
            appState.statusMessage = "Mic error: \(error.localizedDescription)"
        }
    }

    private func stopCommandMode() {
        guard appState.recordingState == .recording && appState.dictationMode == .command else { return }

        let audioSamples = audioEngine.stopRecording()

        guard !audioSamples.isEmpty, let selectedText = selectedTextBeforeCommand else {
            appState.reset()
            floatingPanel.hide()
            return
        }

        Task {
            await processCommand(audioSamples: audioSamples, selectedText: selectedText)
        }
    }

    private func processCommand(audioSamples: [Float], selectedText: String) async {
        appState.recordingState = .transcribing
        appState.statusMessage = "Transcribing command..."

        // Refresh API key
        claudeClient.apiKey = SettingsManager.shared.claudeAPIKey

        do {
            let command = try await transcriptionEngine.transcribe(audioSamples: audioSamples)

            guard !command.isEmpty else {
                appState.statusMessage = "No command detected"
                try? await Task.sleep(for: .seconds(1))
                appState.reset()
                floatingPanel.hide()
                return
            }

            appState.currentTranscript = command
            appState.recordingState = .enhancing
            appState.statusMessage = "Executing: \"\(command)\""

            let appContext = contextDetector.detectCurrentApp()
            let context = DictationContext(
                appName: appContext.name,
                appBundleID: appContext.bundleID,
                appCategory: appContext.category,
                personalDictionary: personalDictionary.entries
            )

            let result = try await textEnhancer.executeCommand(
                command: command,
                selectedText: selectedText,
                context: context
            )

            // Insert the transformed text (replaces selection since text was selected)
            appState.recordingState = .inserting
            textInserter.insertText(result)

            appState.statusMessage = "Done"
            try? await Task.sleep(for: .milliseconds(500))

        } catch {
            appState.statusMessage = "Command error: \(error.localizedDescription)"
            print("Command mode error: \(error)")
            try? await Task.sleep(for: .seconds(2))
        }

        appState.reset()
        floatingPanel.hide()
        selectedTextBeforeCommand = nil
    }

    // MARK: - Streaming Preview

    private func startStreamingPreview() {
        streamingTask?.cancel()
        // Use nonisolated wrapper to avoid inheriting @MainActor from AppDelegate.
        // Transcription is CPU-intensive and must NOT run on the main thread.
        let engine = self.transcriptionEngine
        let audio = self.audioEngine
        let state = self.appState
        streamingTask = Task.detached { [weak state] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { break }

                let isRecording = await state?.recordingState == .recording
                guard isRecording else { break }

                let samples = audio.getCurrentSamples()
                guard samples.count > 8000 else { continue } // At least 0.5s of audio

                if let preview = try? await engine.transcribe(audioSamples: samples) {
                    guard !Task.isCancelled else { break }
                    await MainActor.run {
                        state?.currentTranscript = preview
                    }
                }
            }
        }
    }

    // MARK: - UI Actions

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }

        if let popover, popover.isShown {
            popover.performClose(nil)
        } else {
            popover?.contentViewController = makeMenuBarHostingController()
            popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func openSettings() {
        if let window = settingsWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(
            modelManager: modelManager,
            onModelChange: { [weak self] model in
                self?.changeModel(to: model)
            },
            personalDictionary: personalDictionary
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "FlowVoice Settings"
        window.contentViewController = NSHostingController(rootView: settingsView)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.settingsWindow = window
    }
}
