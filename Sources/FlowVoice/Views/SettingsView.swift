import SwiftUI

struct SettingsView: View {
    @State private var apiKey: String = SettingsManager.shared.claudeAPIKey
    @State private var selectedModel: WhisperModel = SettingsManager.shared.selectedModel
    @State private var activationMode: ActivationMode = SettingsManager.shared.activationMode
    @State private var enhancementEnabled: Bool = SettingsManager.shared.enhancementEnabled
    @State private var contextAware: Bool = SettingsManager.shared.contextAwareFormatting
    @State private var language: String = SettingsManager.shared.language

    @State private var showAPIKey = false
    @State private var selectedTab = 0

    var modelManager: ModelManager
    var onModelChange: ((WhisperModel) -> Void)?
    var personalDictionary: PersonalDictionary

    // Dictionary editing
    @State private var newWord: String = ""
    @State private var newCorrection: String = ""

    var body: some View {
        TabView(selection: $selectedTab) {
            generalTab
                .tabItem { Label("General", systemImage: "gear") }
                .tag(0)

            transcriptionTab
                .tabItem { Label("Transcription", systemImage: "waveform") }
                .tag(1)

            enhancementTab
                .tabItem { Label("Enhancement", systemImage: "sparkles") }
                .tag(2)

            dictionaryTab
                .tabItem { Label("Dictionary", systemImage: "text.book.closed") }
                .tag(3)
        }
        .frame(width: 480, height: 400)
        .onDisappear {
            saveSettings()
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("Activation") {
                Picker("Mode", selection: $activationMode) {
                    ForEach(ActivationMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .onChange(of: activationMode) { _, newValue in
                    SettingsManager.shared.activationMode = newValue
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Hotkeys")
                        .font(.headline)

                    Group {
                        HStack {
                            Text("Dictation:")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(activationMode == .pushToTalk ? "Hold Globe (Fn)" : "Press Globe (Fn)")
                                .font(.system(.body, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.gray.opacity(0.15))
                                )
                        }

                        HStack {
                            Text("Command Mode:")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("Globe (Fn) + C")
                                .font(.system(.body, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.gray.opacity(0.15))
                                )
                        }
                    }
                    .font(.system(size: 12))
                }
            }

            Section("Permissions") {
                Button("Open Accessibility Settings") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
                    )
                }
                Button("Open Microphone Settings") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
                    )
                }
            }

            Section("About") {
                HStack {
                    Text("FlowVoice")
                        .font(.headline)
                    Spacer()
                    Text("v1.0.0")
                        .foregroundStyle(.secondary)
                }
                Text("Local voice dictation powered by WhisperKit + Claude")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Transcription Tab

    private var transcriptionTab: some View {
        Form {
            Section("Whisper Model") {
                ForEach(WhisperModel.allCases) { model in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.displayName)
                                .font(.body)
                            Text(model.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if selectedModel == model {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.blue)
                        }

                        if modelManager.isDownloading && modelManager.currentDownloadModel == model {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedModel = model
                        SettingsManager.shared.selectedModel = model
                        onModelChange?(model)
                    }
                }
            }

            Section("Language") {
                Picker("Language", selection: $language) {
                    Text("English").tag("en")
                    Text("Spanish").tag("es")
                    Text("French").tag("fr")
                    Text("German").tag("de")
                    Text("Portuguese").tag("pt")
                    Text("Italian").tag("it")
                    Text("Japanese").tag("ja")
                    Text("Chinese").tag("zh")
                    Text("Korean").tag("ko")
                    Text("Hindi").tag("hi")
                    Text("Arabic").tag("ar")
                    Text("Auto-detect").tag("auto")
                }
                .onChange(of: language) { _, newValue in
                    SettingsManager.shared.language = newValue
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Enhancement Tab

    private var enhancementTab: some View {
        Form {
            Section("Claude API") {
                HStack {
                    if showAPIKey {
                        TextField("API Key", text: $apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                    } else {
                        SecureField("API Key", text: $apiKey)
                            .textFieldStyle(.roundedBorder)
                    }
                    Button(showAPIKey ? "Hide" : "Show") {
                        showAPIKey.toggle()
                    }
                    .buttonStyle(.borderless)
                }
                .onChange(of: apiKey) { _, newValue in
                    SettingsManager.shared.claudeAPIKey = newValue
                }

                Link("Get an API key from Anthropic",
                     destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                    .font(.caption)
            }

            Section("Features") {
                Toggle("Text Enhancement", isOn: $enhancementEnabled)
                    .onChange(of: enhancementEnabled) { _, newValue in
                        SettingsManager.shared.enhancementEnabled = newValue
                    }

                if enhancementEnabled {
                    Toggle("Context-Aware Formatting", isOn: $contextAware)
                        .onChange(of: contextAware) { _, newValue in
                            SettingsManager.shared.contextAwareFormatting = newValue
                        }

                    Text("Adapts tone and formatting based on the focused app (professional in email, casual in chat, technical in code editors).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if enhancementEnabled {
                Section("How It Works") {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Audio stays on your device (WhisperKit)", systemImage: "lock.shield")
                        Label("Only text is sent to Claude API for cleanup", systemImage: "text.quote")
                        Label("Removes filler words (um, uh, like...)", systemImage: "minus.circle")
                        Label("Handles corrections (\"no wait, I meant...\")", systemImage: "arrow.uturn.backward")
                        Label("Adds proper punctuation", systemImage: "textformat.abc")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Dictionary Tab

    private var dictionaryTab: some View {
        Form {
            Section("Add Correction") {
                HStack {
                    TextField("Spoken word", text: $newWord)
                        .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)
                    TextField("Corrected", text: $newCorrection)
                        .textFieldStyle(.roundedBorder)
                    Button("Add") {
                        personalDictionary.addCorrection(spoken: newWord, corrected: newCorrection)
                        newWord = ""
                        newCorrection = ""
                    }
                    .disabled(newWord.isEmpty || newCorrection.isEmpty)
                }

                Text("When the transcriber outputs the spoken word, it will be automatically corrected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Saved Corrections (\(personalDictionary.entries.count))") {
                if personalDictionary.entries.isEmpty {
                    Text("No corrections saved yet. Corrections will also be learned automatically when you edit transcriptions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(personalDictionary.entries.sorted(by: { $0.key < $1.key })), id: \.key) { key, value in
                        HStack {
                            Text(key)
                                .foregroundStyle(.secondary)
                                .strikethrough()
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.tertiary)
                                .font(.caption)
                            Text(value)
                                .fontWeight(.medium)
                            Spacer()
                            Button(role: .destructive) {
                                personalDictionary.removeCorrection(spoken: key)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func saveSettings() {
        SettingsManager.shared.claudeAPIKey = apiKey
        SettingsManager.shared.selectedModel = selectedModel
        SettingsManager.shared.activationMode = activationMode
        SettingsManager.shared.enhancementEnabled = enhancementEnabled
        SettingsManager.shared.contextAwareFormatting = contextAware
        SettingsManager.shared.language = language
    }
}
