import Cocoa
import SwiftUI
import AVFoundation
import SwiftData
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
           let handle = try? FileHandle(forWritingTo: logFile) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        }
    }
}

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
    private let textFormatter = TextFormatter()
    private let claudeClient = ClaudeAPIClient()

    // UI
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let floatingPanel = FloatingPanelController()
    private let dockWidget = DockWidgetController()
    private var settingsWindow: NSWindow?
    private var historyWindow: NSWindow?

    // History persistence
    private var modelContainer: ModelContainer?

    // State for command mode
    private var selectedTextBeforeCommand: String?
    private var streamingTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FlowLog.log("App launching...")
        setupHistoryStore()
        setupClaudeClient()
        setupMenuBar()
        setupHotkeys()
        setupAudioLevelCallback()
        setupDockWidget()

        Task {
            // Request microphone permission upfront
            let micGranted = await AudioEngine.requestMicrophonePermission()
            NSLog("[FlowVoice] Microphone permission: \(micGranted)")
            if !micGranted {
                showAlert(
                    title: "Microphone Access Required",
                    message: "FlowVoice needs microphone access to transcribe your speech.\n\nPlease go to:\nSystem Settings → Privacy & Security → Microphone\nand enable FlowVoice.",
                    showSettingsButton: true
                )
            }

            await loadSelectedModel()
        }

        // Check if accessibility permission (event tap) failed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if self?.hotkeyManager.eventTap == nil {
                NSLog("[FlowVoice] Event tap FAILED - no accessibility permission")
                self?.showAlert(
                    title: "Accessibility Access Required",
                    message: "FlowVoice needs Accessibility access to detect keyboard shortcuts.\n\nPlease go to:\nSystem Settings → Privacy & Security → Accessibility\nand enable FlowVoice.\n\nAfter granting access, restart FlowVoice.",
                    showSettingsButton: true
                )
            } else {
                NSLog("[FlowVoice] Event tap OK - hotkeys active")
                let hotkey = SettingsManager.shared.customHotkey
                NSLog("[FlowVoice] Trigger key: \(hotkey.displayName) (keyCode=\(hotkey.keyCode), modifierOnly=\(hotkey.isModifierOnly))")
            }
        }

        // Open settings on first launch so user can configure API key
        if SettingsManager.shared.claudeAPIKey.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.openSettings()
            }
        }
    }

    private func showAlert(title: String, message: String, showSettingsButton: Bool = false) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        if showSettingsButton {
            alert.addButton(withTitle: "Open System Settings")
        }
        let response = alert.runModal()
        if showSettingsButton && response == .alertSecondButtonReturn {
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            )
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

    private func setupAudioLevelCallback() {
        audioEngine.onAudioLevel = { [weak self] level in
            // Already dispatched to main thread by AudioEngine
            self?.appState.audioLevel = level
        }
    }

    private func setupDockWidget() {
        dockWidget.show(
            appState: appState,
            onRecord: { [weak self] in
                self?.startDictation()
            },
            onStop: { [weak self] in
                self?.stopDictation()
            },
            onCancel: { [weak self] in
                self?.cancelDictation()
            },
            onRetry: { [weak self] record in
                // For retry: start a new recording (we don't store raw audio)
                self?.startDictation()
            },
            onDismiss: { [weak self] in
                self?.dockWidget.setVisible(false)
            }
        )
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
                onModelChange: { [weak self] model in
                    self?.changeModel(to: model)
                },
                onModelDownload: { [weak self] model in
                    self?.downloadModel(model)
                },
                onOpenHistory: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.openHistory()
                },
                onQuit: {
                    NSApplication.shared.terminate(nil)
                }
            )
        )
    }

    private func setupHotkeys() {
        hotkeyManager.setPTTHotkey(SettingsManager.shared.customHotkey)
        hotkeyManager.setToggleHotkey(SettingsManager.shared.toggleHotkey)

        hotkeyManager.onRecordingStart = { [weak self] in
            NSLog("[FlowVoice] Hotkey triggered -> startDictation")
            self?.startDictation()
        }

        hotkeyManager.onRecordingStop = { [weak self] in
            NSLog("[FlowVoice] Hotkey released -> stopDictation")
            self?.stopDictation()
        }

        hotkeyManager.onCommandModeStart = { [weak self] in
            NSLog("[FlowVoice] Command mode triggered")
            self?.startCommandMode()
        }

        hotkeyManager.onCommandModeStop = { [weak self] in
            NSLog("[FlowVoice] Command mode released")
            self?.stopCommandMode()
        }

        hotkeyManager.start()
    }

    // MARK: - Menu Bar Icon

    private func updateMenuBarIcon(recording: Bool) {
        if let button = statusItem?.button {
            let name = recording ? "waveform.circle.fill" : "waveform.circle"
            button.image = NSImage(systemSymbolName: name, accessibilityDescription: "FlowVoice")
            if recording {
                button.contentTintColor = .systemRed
            } else {
                button.contentTintColor = nil
            }
        }
    }

    // MARK: - Model Loading

    func loadSelectedModel() async {
        let model = SettingsManager.shared.selectedModel
        appState.selectedModel = model
        appState.isModelLoaded = false
        appState.isModelDownloading = true
        appState.statusMessage = "Loading \(model.displayName)..."
        NSLog("[FlowVoice] Loading model: \(model.rawValue)...")

        // Run heavy WhisperKit initialization off the main actor to avoid deadlocks
        let engine = self.transcriptionEngine
        do {
            try await Task.detached {
                try await engine.loadModel(model)
            }.value
            appState.isModelLoaded = true
            appState.statusMessage = "Ready"
            modelManager.markModelDownloaded(model)
            NSLog("[FlowVoice] Model loaded successfully: \(model.rawValue)")
        } catch {
            appState.statusMessage = "Model load failed: \(error.localizedDescription)"
            NSLog("[FlowVoice] Failed to load model: \(error)")
        }

        appState.isModelDownloading = false
    }

    func changeModel(to model: WhisperModel) {
        SettingsManager.shared.selectedModel = model
        Task {
            await loadSelectedModel()
        }
    }

    func downloadModel(_ model: WhisperModel) {
        Task {
            do {
                try await modelManager.downloadModel(model)
                NSLog("[FlowVoice] Model downloaded: \(model.rawValue)")
                // Auto-load the downloaded model
                await loadSelectedModel()
            } catch {
                NSLog("[FlowVoice] Download failed for \(model.rawValue): \(error)")
                appState.statusMessage = "Download failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Dictation Flow

    private func startDictation() {
        // Allow retry from error state, and also reset stuck processing states
        switch appState.recordingState {
        case .idle, .error:
            break // OK to proceed
        case .transcribing, .enhancing, .inserting:
            // If stuck in a processing state (e.g. from a previous failed attempt), reset
            NSLog("[FlowVoice] startDictation: resetting stuck state \(appState.recordingState)")
            appState.reset()
        case .recording:
            NSLog("[FlowVoice] startDictation skipped: already recording")
            return
        }

        // If model isn't loaded yet but is downloading, still start recording.
        // We'll capture audio now and transcribe once the model is ready.
        if !appState.isModelLoaded && !appState.isModelDownloading {
            NSLog("[FlowVoice] startDictation skipped: no model available")
            appState.statusMessage = "No model loaded. Open Settings to select one."
            appState.recordingState = .error
            appState.errorMessage = appState.statusMessage
            dockWidget.setVisible(false)
            floatingPanel.show(
                appState: appState,
                onCancel: { [weak self] in
                    self?.appState.reset()
                    self?.floatingPanel.hide()
                    self?.dockWidget.setVisible(true)
                },
                onStop: { [weak self] in
                    self?.appState.reset()
                    self?.floatingPanel.hide()
                    self?.dockWidget.setVisible(true)
                }
            )
            Task {
                try? await Task.sleep(for: .seconds(2))
                appState.reset()
                floatingPanel.hide()
                dockWidget.setVisible(true)
            }
            return
        }

        appState.dictationMode = .dictation
        appState.recordingState = .recording
        appState.currentTranscript = ""
        appState.enhancedText = ""
        appState.errorMessage = ""
        appState.recordingStartTime = Date()

        updateMenuBarIcon(recording: true)
        dockWidget.setVisible(false)
        floatingPanel.show(
            appState: appState,
            onCancel: { [weak self] in self?.cancelDictation() },
            onStop: { [weak self] in self?.stopDictation() }
        )

        do {
            try audioEngine.startRecording()
            if appState.isModelLoaded {
                appState.statusMessage = "Listening..."
            } else {
                appState.statusMessage = "Listening... (model loading)"
            }
            NSLog("[FlowVoice] Recording started, mic active (model loaded: \(appState.isModelLoaded))")
            if appState.isModelLoaded {
                startStreamingPreview()
            }
        } catch {
            appState.recordingState = .error
            appState.errorMessage = error.localizedDescription
            appState.statusMessage = "Mic error: \(error.localizedDescription)"
            updateMenuBarIcon(recording: false)
            NSLog("[FlowVoice] Failed to start recording: \(error)")
            // Auto-hide after showing error for 2 seconds
            Task {
                try? await Task.sleep(for: .seconds(2))
                appState.reset()
                floatingPanel.hide()
                dockWidget.setVisible(true)
            }
        }
    }

    private func cancelDictation() {
        guard appState.recordingState == .recording else { return }
        streamingTask?.cancel()
        streamingTask = nil
        _ = audioEngine.stopRecording()
        appState.reset()
        updateMenuBarIcon(recording: false)
        floatingPanel.hide()
        dockWidget.setVisible(true)
        NSLog("[FlowVoice] Dictation cancelled")
    }

    private func stopDictation() {
        // If we're in error state (e.g. model not loaded popup), just dismiss
        if appState.recordingState == .error {
            appState.reset()
            updateMenuBarIcon(recording: false)
            floatingPanel.hide()
            return
        }

        guard appState.recordingState == .recording else { return }

        streamingTask?.cancel()
        streamingTask = nil

        let audioSamples = audioEngine.stopRecording()
        NSLog("[FlowVoice] Recording stopped, got \(audioSamples.count) samples (\(String(format: "%.1f", Double(audioSamples.count) / 16000.0))s audio)")

        guard !audioSamples.isEmpty else {
            appState.reset()
            updateMenuBarIcon(recording: false)
            floatingPanel.hide()
            dockWidget.setVisible(true)
            return
        }

        Task {
            await processDictation(audioSamples: audioSamples)
        }
    }

    private func processDictation(audioSamples: [Float]) async {
        // Wait for model to finish loading if needed
        if !appState.isModelLoaded {
            appState.recordingState = .transcribing
            appState.statusMessage = "Waiting for model..."
            NSLog("[FlowVoice] Model not ready yet, waiting...")
            // Poll until model is loaded (max 30 seconds)
            for _ in 0..<60 {
                if appState.isModelLoaded { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
            guard appState.isModelLoaded else {
                appState.recordingState = .error
                appState.errorMessage = "Model failed to load"
                appState.statusMessage = "Model failed to load"
                try? await Task.sleep(for: .seconds(2))
                appState.reset()
                updateMenuBarIcon(recording: false)
                floatingPanel.hide()
                dockWidget.setVisible(true)
                return
            }
            NSLog("[FlowVoice] Model ready, proceeding with transcription")
        }

        // Step 1: Transcribe
        appState.recordingState = .transcribing
        appState.statusMessage = "Transcribing..."
        NSLog("[FlowVoice] Transcribing \(audioSamples.count) samples...")

        do {
            let language = SettingsManager.shared.language
            let rawTranscript = try await transcriptionEngine.transcribe(
                audioSamples: audioSamples,
                language: language == "auto" ? "en" : language
            )

            NSLog("[FlowVoice] Transcription result: \"\(rawTranscript)\"")

            guard !rawTranscript.isEmpty else {
                appState.statusMessage = "No speech detected"
                try? await Task.sleep(for: .seconds(1))
                appState.reset()
                updateMenuBarIcon(recording: false)
                floatingPanel.hide()
                dockWidget.setVisible(true)
                return
            }

            // Apply personal dictionary corrections
            let correctedTranscript = personalDictionary.applyCorrections(to: rawTranscript)

            // Apply smart formatting (voice commands for lists, punctuation, paragraphs)
            let formattedTranscript = textFormatter.format(correctedTranscript)
            NSLog("[FlowVoice] After formatting: \"\(formattedTranscript)\"")
            appState.currentTranscript = formattedTranscript

            // Step 2: Enhance (if enabled and API key is set)
            let finalText: String
            var wasEnhanced = false

            // Refresh API key in case user changed it in settings
            claudeClient.apiKey = SettingsManager.shared.claudeAPIKey

            if SettingsManager.shared.enhancementEnabled && !SettingsManager.shared.claudeAPIKey.isEmpty {
                appState.recordingState = .enhancing
                appState.statusMessage = "Enhancing..."
                NSLog("[FlowVoice] Enhancing with Claude...")

                let appContext = contextDetector.detectCurrentApp()
                let context = DictationContext(
                    appName: appContext.name,
                    appBundleID: appContext.bundleID,
                    appCategory: appContext.category,
                    personalDictionary: personalDictionary.entries
                )

                do {
                    finalText = try await textEnhancer.enhance(
                        rawTranscript: formattedTranscript,
                        context: context
                    )
                    wasEnhanced = true
                    NSLog("[FlowVoice] Enhanced: \"\(finalText)\"")
                } catch {
                    // Fall back to raw transcript on enhancement failure
                    NSLog("[FlowVoice] Enhancement failed, using formatted transcript: \(error)")
                    finalText = formattedTranscript
                }
            } else {
                NSLog("[FlowVoice] Enhancement skipped (disabled or no API key)")
                finalText = formattedTranscript
            }

            appState.enhancedText = finalText

            // Step 3: Insert
            appState.recordingState = .inserting
            appState.statusMessage = "Inserting..."
            NSLog("[FlowVoice] Inserting text: \"\(finalText)\"")

            textInserter.insertText(finalText)

            // Save to history
            let insertedApp = contextDetector.detectCurrentApp().name
            appState.addToHistory(finalText, wasEnhanced: wasEnhanced, appName: insertedApp)

            // Auto-expand dock so the user can see/copy the transcription
            // (especially useful when no input field is focused)
            dockWidget.expand()

            appState.statusMessage = "Done"
            // Show green checkmark briefly, then auto-hide
            try? await Task.sleep(for: .milliseconds(600))

        } catch {
            // Show error state (red circle)
            appState.recordingState = .error
            appState.errorMessage = error.localizedDescription
            appState.statusMessage = "Error: \(error.localizedDescription)"
            NSLog("[FlowVoice] Dictation error: \(error)")
            // Save failed transcription to history so user can see what went wrong
            let partial = appState.currentTranscript
            if !partial.isEmpty {
                appState.addToHistory(partial, status: .failed, appName: nil)
            }
            dockWidget.expand()
            // Show error for 3 seconds before hiding
            try? await Task.sleep(for: .seconds(3))
        }

        appState.reset()
        updateMenuBarIcon(recording: false)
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

        updateMenuBarIcon(recording: true)
        dockWidget.setVisible(false)
        floatingPanel.show(
            appState: appState,
            onCancel: { [weak self] in self?.cancelCommandMode() },
            onStop: { [weak self] in self?.stopCommandMode() }
        )

        do {
            try audioEngine.startRecording()
            appState.statusMessage = "Listening for command..."
        } catch {
            appState.recordingState = .idle
            appState.dictationMode = .dictation
            appState.statusMessage = "Mic error: \(error.localizedDescription)"
            updateMenuBarIcon(recording: false)
        }
    }

    private func cancelCommandMode() {
        guard appState.recordingState == .recording && appState.dictationMode == .command else { return }
        _ = audioEngine.stopRecording()
        appState.reset()
        updateMenuBarIcon(recording: false)
        floatingPanel.hide()
        dockWidget.setVisible(true)
        selectedTextBeforeCommand = nil
        NSLog("[FlowVoice] Command mode cancelled")
    }

    private func stopCommandMode() {
        guard appState.recordingState == .recording && appState.dictationMode == .command else { return }

        let audioSamples = audioEngine.stopRecording()

        guard !audioSamples.isEmpty, let selectedText = selectedTextBeforeCommand else {
            appState.reset()
            updateMenuBarIcon(recording: false)
            floatingPanel.hide()
            dockWidget.setVisible(true)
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
            NSLog("[FlowVoice] Command: \"\(command)\"")

            guard !command.isEmpty else {
                appState.statusMessage = "No command detected"
                try? await Task.sleep(for: .seconds(1))
                appState.reset()
                updateMenuBarIcon(recording: false)
                floatingPanel.hide()
                dockWidget.setVisible(true)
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
            NSLog("[FlowVoice] Command mode error: \(error)")
            try? await Task.sleep(for: .seconds(2))
        }

        appState.reset()
        updateMenuBarIcon(recording: false)
        floatingPanel.hide()
        dockWidget.setVisible(true)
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
            appState: appState,
            modelManager: modelManager,
            onModelChange: { [weak self] model in
                self?.changeModel(to: model)
            },
            onHotkeyChange: { [weak self] hotkey in
                self?.hotkeyManager.setPTTHotkey(hotkey)
            },
            onToggleHotkeyChange: { [weak self] hotkey in
                self?.hotkeyManager.setToggleHotkey(hotkey)
            },
            onModelDownload: { [weak self] model in
                self?.downloadModel(model)
            },
            onPauseHotkey: { [weak self] in
                self?.hotkeyManager.pause()
            },
            onResumeHotkey: { [weak self] in
                self?.hotkeyManager.resume()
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

    private func setupHistoryStore() {
        do {
            let container = try ModelContainer(for: TranscriptionRecord.self)
            self.modelContainer = container
            let store = HistoryStore(context: container.mainContext)
            HistoryMigrator.migrateIfNeeded(store: store)
            appState.attachStore(store)
        } catch {
            NSLog("[FlowVoice] Failed to init history store: \(error.localizedDescription)")
        }
    }

    func openHistory() {
        if let window = historyWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard let store = appState.historyStore else { return }

        let view = HistoryView(store: store) { [weak self] text in
            self?.reinsertFromHistory(text)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "FlowVoice History"
        window.contentViewController = NSHostingController(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.historyWindow = window
    }

    private func reinsertFromHistory(_ text: String) {
        // Re-insert into whatever app is now frontmost. Mirror the normal insertion path.
        textInserter.insertText(text)
    }
}
