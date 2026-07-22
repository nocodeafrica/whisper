import SwiftUI

struct SettingsView: View {
    @State private var apiKey: String = SettingsManager.shared.claudeAPIKey
    @State private var selectedModel: WhisperModel = SettingsManager.shared.selectedModel
    @State private var enhancementEnabled: Bool = SettingsManager.shared.enhancementEnabled
    @State private var contextAware: Bool = SettingsManager.shared.contextAwareFormatting
    @State private var language: String = SettingsManager.shared.language

    @State private var hotkey: CustomHotkey = SettingsManager.shared.customHotkey
    @State private var toggleHotkey: CustomHotkey = SettingsManager.shared.toggleHotkey

    @State private var showAPIKey = false
    @State private var selectedTab = 0

    @Bindable var appState: AppState
    var modelManager: ModelManager
    var onModelChange: ((WhisperModel) -> Void)?
    var onHotkeyChange: ((CustomHotkey) -> Void)?
    var onToggleHotkeyChange: ((CustomHotkey) -> Void)?
    var onModelDownload: ((WhisperModel) -> Void)?
    var onPauseHotkey: (() -> Void)?
    var onResumeHotkey: (() -> Void)?
    var personalDictionary: PersonalDictionary

    // Dictionary editing
    @State private var newWord: String = ""
    @State private var newCorrection: String = ""

    var body: some View {
        NavigationStack {
            TabView(selection: $selectedTab) {
                ScrollView {
                    generalTab
                        .padding(20)
                }
                .tabItem { Label("General", systemImage: "gearshape.fill") }
                .tag(0)

                ScrollView {
                    transcriptionTab
                        .padding(20)
                }
                .tabItem { Label("Transcription", systemImage: "waveform") }
                .tag(1)

                ScrollView {
                    enhancementTab
                        .padding(20)
                }
                .tabItem { Label("Enhancement", systemImage: "sparkles") }
                .tag(2)

                ScrollView {
                    dictionaryTab
                        .padding(20)
                }
                .tabItem { Label("Dictionary", systemImage: "character.book.closed.fill") }
                .tag(3)

                ScrollView {
                    appearanceTab
                        .padding(20)
                }
                .tabItem { Label("Appearance", systemImage: "waveform.path.ecg") }
                .tag(4)
            }
            .navigationTitle(tabTitle)
        }
        .frame(width: 520, height: 580)
        .onDisappear {
            saveSettings()
        }
    }

    private var tabTitle: String {
        switch selectedTab {
        case 0: return "General Settings"
        case 1: return "Transcription Engine"
        case 2: return "AI Enhancement"
        case 3: return "Personal Dictionary"
        case 4: return "Appearance"
        default: return "Settings"
        }
    }

    // MARK: - Appearance Tab

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingsSection("Waveform Style") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                    GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(WaveformStyle.allCases) { style in
                        waveformStyleTile(style)
                    }
                }
            }

            settingsSection("Accent Color") {
                HStack(spacing: 12) {
                    ForEach(WaveformAccent.presets, id: \.hex) { preset in
                        let selected = appState.waveformAccentHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                        Button {
                            appState.waveformAccentHex = preset.hex
                        } label: {
                            Circle()
                                .fill(Color(hex: preset.hex))
                                .frame(width: 30, height: 30)
                                .overlay(
                                    Circle().strokeBorder(Color.primary, lineWidth: selected ? 2.5 : 0)
                                        .padding(-3)
                                )
                                .shadow(color: Color(hex: preset.hex).opacity(0.5), radius: selected ? 6 : 0)
                        }
                        .buttonStyle(.plain)
                        .help(preset.name)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func waveformStyleTile(_ style: WaveformStyle) -> some View {
        let selected = appState.waveformStyle == style
        return Button {
            appState.waveformStyle = style
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.9))
                    ReactiveWaveform(
                        style: style,
                        color: appState.waveformAccent,
                        height: 52,
                        synthetic: true
                    )
                    .padding(.horizontal, 10)
                }
                .frame(height: 66)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? appState.waveformAccent : Color.white.opacity(0.08),
                                      lineWidth: selected ? 2 : 1)
                )

                HStack(spacing: 5) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(appState.waveformAccent)
                    }
                    Text(style.displayName)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - General Tab

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingsSection("Shortcuts") {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Push to Talk")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                        Text("Hold to record, release to transcribe")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        ShortcutRecorderView(
                            hotkey: $hotkey,
                            onStartRecording: { onPauseHotkey?() },
                            onStopRecording: { onResumeHotkey?() },
                            onChange: { newHotkey in
                                SettingsManager.shared.customHotkey = newHotkey
                                onHotkeyChange?(newHotkey)
                            }
                        )
                    }

                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Toggle Recording")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                        Text("Tap to start, tap again to stop and transcribe")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        ShortcutRecorderView(
                            hotkey: $toggleHotkey,
                            onStartRecording: { onPauseHotkey?() },
                            onStopRecording: { onResumeHotkey?() },
                            onChange: { newHotkey in
                                SettingsManager.shared.toggleHotkey = newHotkey
                                onToggleHotkeyChange?(newHotkey)
                            }
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Active Shortcuts")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)

                        HStack {
                            shortcutKey("Hold \(hotkey.shortLabel)")
                            Spacer()
                            Text("Push to Talk")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            shortcutKey("Tap \(toggleHotkey.shortLabel)")
                            Spacer()
                            Text("Toggle Recording")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            shortcutKey(hotkey.commandModeLabel)
                            Spacer()
                            Text("Command Mode")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.03))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    if let note = hotkey.setupNote {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.caption)
                            Text(note)
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(.orange)
                        .padding(.top, 4)
                    }
                }
            }

            settingsSection("System Permissions") {
                HStack(spacing: 12) {
                    permissionButton("Accessibility", icon: "hand.raised.fill") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                    permissionButton("Microphone", icon: "mic.fill") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                    }
                }
            }

            VStack(alignment: .center, spacing: 4) {
                Text("FlowVoice v1.0")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                Text("Local Intelligence • Premium Dictation")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
    }

    // MARK: - Transcription Tab

    private var transcriptionTab: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingsSection("Whisper Intelligence") {
                VStack(spacing: 8) {
                    ForEach(WhisperModel.allCases) { model in
                        modelCard(model)
                    }
                }
            }

            settingsSection("Language Support") {
                settingsRow("Primary Language") {
                    Picker("", selection: $language) {
                        Group {
                            Text("English").tag("en")
                            Text("Spanish").tag("es")
                            Text("French").tag("fr")
                            Text("German").tag("de")
                            Text("Portuguese").tag("pt")
                        }
                        Group {
                            Text("Italian").tag("it")
                            Text("Japanese").tag("ja")
                            Text("Chinese").tag("zh")
                            Text("Korean").tag("ko")
                            Text("Auto-detect").tag("auto")
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                .onChange(of: language) { _, newValue in
                    SettingsManager.shared.language = newValue
                }
            }
        }
    }

    // MARK: - Enhancement Tab

    private var enhancementTab: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingsSection("Cloud Enrichment") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        if showAPIKey {
                            TextField("Claude API Key", text: $apiKey)
                                .textFieldStyle(.plain)
                                .font(.system(.body, design: .monospaced))
                        } else {
                            SecureField("Claude API Key", text: $apiKey)
                                .textFieldStyle(.plain)
                        }

                        Button {
                            showAPIKey.toggle()
                        } label: {
                            Image(systemName: showAPIKey ? "eye.slash.fill" : "eye.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )

                    Link(destination: URL(string: "https://console.anthropic.com/settings/keys")!) {
                        HStack(spacing: 4) {
                            Text("Get an API key from Anthropic")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                }
                .onChange(of: apiKey) { _, newValue in
                    SettingsManager.shared.claudeAPIKey = newValue
                }
            }

            settingsSection("Advanced Features") {
                VStack(spacing: 16) {
                    Toggle("AI Text Enhancement", isOn: $enhancementEnabled)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .toggleStyle(SwitchToggleStyle(tint: .purple))
                        .onChange(of: enhancementEnabled) { _, newValue in
                            SettingsManager.shared.enhancementEnabled = newValue
                        }

                    if enhancementEnabled {
                        VStack(alignment: .leading, spacing: 12) {
                            settingsRow("Context-Aware Formatting") {
                                Toggle("", isOn: $contextAware)
                                    .labelsHidden()
                                    .toggleStyle(SwitchToggleStyle(tint: .purple))
                            }
                            .onChange(of: contextAware) { _, newValue in
                                SettingsManager.shared.contextAwareFormatting = newValue
                            }

                            Text("Adapts tone and formatting based on your active application (Professional in Outlook, casual in Slack, precise in VS Code).")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)
                        }
                        .padding(12)
                        .background(Color.purple.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.3), value: enhancementEnabled)
            }
        }
    }

    // MARK: - Dictionary Tab

    private var dictionaryTab: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingsSection("Custom Vocabulary") {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        TextField("Spoken word", text: $newWord)
                            .textFieldStyle(.plain)
                            .padding(8)
                            .background(Color.primary.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        Image(systemName: "arrow.right")
                            .foregroundStyle(.tertiary)

                        TextField("Correction", text: $newCorrection)
                            .textFieldStyle(.plain)
                            .padding(8)
                            .background(Color.primary.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        Button {
                            personalDictionary.addCorrection(spoken: newWord, corrected: newCorrection)
                            newWord = ""
                            newCorrection = ""
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(newWord.isEmpty || newCorrection.isEmpty ? Color.secondary : Color.blue)
                        }
                        .buttonStyle(.plain)
                        .disabled(newWord.isEmpty || newCorrection.isEmpty)
                    }

                    Text("Teach the engine specific names, acronyms, or corrections.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            settingsSection("Library (\(personalDictionary.entries.count))") {
                if personalDictionary.entries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "book.closed")
                            .font(.largeTitle)
                            .foregroundStyle(.quaternary)
                        Text("No custom entries yet")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    VStack(spacing: 1) {
                        ForEach(Array(personalDictionary.entries.sorted(by: { $0.key < $1.key })), id: \.key) { key, value in
                            HStack {
                                Text(key)
                                    .foregroundStyle(.secondary)
                                    .strikethrough()
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Text(value)
                                    .fontWeight(.semibold)
                                Spacer()
                                Button {
                                    personalDictionary.removeCorrection(spoken: key)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary.opacity(0.5))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.02))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.primary.opacity(0.05), lineWidth: 0.5)
                    )
                }
            }
        }
    }

    // MARK: - Components

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            content()
        }
    }

    private func settingsRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: .medium, design: .rounded))
            Spacer()
            content()
        }
    }

    private func modelCard(_ model: WhisperModel) -> some View {
        let isSelected = selectedModel == model
        let isDownloaded = modelManager.isModelDownloaded(model)
        let isCurrentlyDownloading = modelManager.isDownloading && modelManager.currentDownloadModel == model

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(model.displayName)
                            .font(.system(size: 13, weight: .bold, design: .rounded))

                        if isSelected && isDownloaded {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                Text("Active")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(.green)
                        } else if isDownloaded {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark.circle")
                                    .font(.caption)
                                Text("Ready")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(.blue)
                        }
                    }

                    Text(model.description)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isCurrentlyDownloading {
                    ProgressView()
                        .controlSize(.small)
                } else if isSelected && isDownloaded {
                    // Active model — no action needed
                } else if isDownloaded {
                    Text("Tap to select")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.blue)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 11))
                        Text("Tap to download")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(12)

            // Download progress bar
            if isCurrentlyDownloading {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(.blue)
                    Text("Downloading model...")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
        .background(
            isSelected && isDownloaded
                ? Color.green.opacity(0.06)
                : isDownloaded
                    ? Color.blue.opacity(0.04)
                    : Color.primary.opacity(0.03)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isSelected && isDownloaded
                        ? Color.green.opacity(0.3)
                        : isDownloaded
                            ? Color.blue.opacity(0.15)
                            : Color.clear,
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isCurrentlyDownloading else { return }
            if isDownloaded {
                // Already downloaded — just switch to it
                selectedModel = model
                SettingsManager.shared.selectedModel = model
                onModelChange?(model)
            } else {
                // Not downloaded — download and then switch
                selectedModel = model
                SettingsManager.shared.selectedModel = model
                onModelDownload?(model)
            }
        }
    }

    private func shortcutKey(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
    }

    private func permissionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func saveSettings() {
        SettingsManager.shared.claudeAPIKey = apiKey
        SettingsManager.shared.selectedModel = selectedModel
        SettingsManager.shared.enhancementEnabled = enhancementEnabled
        SettingsManager.shared.contextAwareFormatting = contextAware
        SettingsManager.shared.language = language
        SettingsManager.shared.customHotkey = hotkey
        SettingsManager.shared.toggleHotkey = toggleHotkey
    }
}
