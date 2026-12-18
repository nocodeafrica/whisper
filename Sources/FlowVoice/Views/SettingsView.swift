import AVFoundation
import SwiftUI

struct PreferenceRow<Trailing: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let control: Trailing
    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.flow(14.5, .medium))
                Text(detail).font(.flow(13)).foregroundStyle(Flow.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            control.font(.flow(13, .medium))
        }.padding(.vertical, 16)
    }
}
struct WidgetPreference: FlowSurface {
    let app: AppDelegate
    var body: some View {
        PreferenceRow(
            title: "Floating recorder",
            detail: "Drag the waveform to move it. Click it during recording to see the transcript."
        ) {
            Button("Reset position", action: app.recenterRecorder).buttonStyle(FlowButton())
            Toggle("Floating recorder", isOn: Binding(get: { state.showDock }, set: { app.showWidget($0) }))
                .toggleStyle(.switch).labelsHidden()
        }
    }
}

struct SettingsView: FlowSurface {
    let app: AppDelegate
    @AppStorage("enhancementEnabled") private var enabled = true
    @AppStorage("contextAwareFormatting") private var contextual = true
    @State private var key = ""
    @State private var saved = false
    var body: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "Settings") { SearchButton(app: app) }
            Picker("Settings", selection: $s.settingsTab) {
                ForEach(SettingsTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large).fixedSize().padding(.bottom, 24)
            switch state.settingsTab {
            case .general:
                Text("Recording").heading(16)
                PreferenceRow(title: "Microphone", detail: "Choose your audio input.") { DevicePicker(app: app) }
                Divider()
                PreferenceRow(title: "Language", detail: "Spoken language for transcription.") {
                    LanguagePicker(app: app)
                }
                Divider()
                WidgetPreference(app: app)
                Divider()
                PreferenceRow(title: "Keyboard shortcuts", detail: "Change push to talk and hands-free recording.") {
                    Button("Shortcuts", systemImage: "keyboard") { app.open(.shortcuts) }.buttonStyle(FlowButton())
                }
                Divider()
                PreferenceRow(title: "First name", detail: "Personalize your greeting on Home.") {
                    TextField("First name", text: $s.displayName).flowField().frame(width: 180)
                }
                Text("Mac permissions").heading(16).padding(.top, 14)
                PreferenceRow(
                    title: "Microphone & Accessibility",
                    detail: "Record speech, use shortcuts and insert text into other apps."
                ) {
                    HStack {
                        Button("Microphone") { privacy("Microphone") }.buttonStyle(FlowButton())
                        Button("Accessibility") { privacy("Accessibility") }.buttonStyle(FlowButton())
                    }
                }
            case .languages: LanguageSettings(app:app)
            case .assistant: AssistantSettings(app:app)
            case .transcription:
                Text("On-device speech recognition").heading(17)
                Text("Choose a Whisper model. Larger models use more memory.").foregroundStyle(Flow.muted).padding(
                    .vertical, 10)
                ModelList(app: app)
                PreferenceRow(
                    title: "Keep conversations verbatim",
                    detail:
                        "From one minute, save every section locally without dictation commands, dictionary changes or Claude cleanup."
                ) {
                    Toggle("Keep conversations verbatim", isOn: $s.preserveConversation).toggleStyle(.switch)
                        .labelsHidden().disabled(state.recordingState != .idle)
                }
                FlowNote(
                    text: "Choosing a model that isn’t on your Mac starts a download. Audio stays on this Mac.",
                    icon: "arrow.down.circle"
                )
                .padding(.top, 16)
            case .enhancement:
                Text("Text enhancement").heading(17)
                PreferenceRow(
                    title: "Clean up dictations with Claude", detail: "Remove filler words and smooth out phrasing."
                ) {
                    Toggle("Clean up dictations", isOn: $enabled).toggleStyle(.switch).labelsHidden()
                }
                if enabled {
                    Divider()
                    PreferenceRow(
                        title: "Match the active app", detail: "Adapt the tone for messages, documents and email."
                    ) {
                        Toggle("Match the active app", isOn: $contextual).toggleStyle(.switch).labelsHidden()
                    }
                }
                Text("Anthropic API key").heading(16).padding(.vertical, 15)
                HStack {
                    SecureField("API key", text: $key).flowField().onChange(of: key) { _, _ in saved = false }
                    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                    let currentKey = SettingsManager.shared.claudeAPIKey
                    let removing = trimmed.isEmpty && !currentKey.isEmpty
                    Button(saved ? (trimmed.isEmpty ? "Removed" : "Saved") : removing ? "Remove key" : "Save key") {
                        SettingsManager.shared.claudeAPIKey = trimmed
                        saved = true
                    }.buttonStyle(FlowButton(primary: !removing)).disabled(saved || trimmed == currentKey)
                }
                Link(
                    "Get an API key from Anthropic",
                    destination: URL(string: "https://console.anthropic.com/settings/keys")!
                )
                .foregroundStyle(Flow.orange).padding(.vertical, 16)
                FlowNote(
                    text:
                        "With a key, enhancement sends text, dictionary entries and optional app context to Claude. Voice edits send the selection and your command. Audio stays on your Mac.",
                    icon: "lock.shield")
            }
        }.onAppear { key = SettingsManager.shared.claudeAPIKey }
    }
    private func privacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
    }
}

struct ModelList: FlowSurface {
    let app: AppDelegate
    var compact = false
    var close: () -> Void = {}
    var body: some View {
        VStack(spacing: compact ? 3 : 9) {
            ForEach(WhisperModel.allCases) { model in
                let active = state.selectedModel == model
                let local = app.modelManager.isModelDownloaded(model)
                Button {
                    close()
                    app.changeModel(to: model)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "cpu").font(.system(size: compact ? 16 : 21))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Whisper \(model.title)").font(.flow(compact ? 13 : 14, .semibold))
                            if !compact { Text(model.description).font(.flow(13)).foregroundStyle(Flow.muted) }
                        }
                        Spacer()
                        Text(model.size).font(.flow(12)).foregroundStyle(Flow.muted)
                        if state.isModelDownloading && active {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(
                                systemName: active && state.isModelLoaded
                                    ? "checkmark.circle.fill" : local ? "circle" : "arrow.down.circle"
                            )
                            .foregroundStyle(active ? Flow.orange : Flow.muted)
                        }
                    }.padding(compact ? 10 : 16)
                        .background(
                            active ? Flow.orange.opacity(0.065) : .white, in: RoundedRectangle(cornerRadius: 11)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11).stroke(active ? Flow.orange.opacity(0.24) : Flow.line))
                }.buttonStyle(FlatButton()).disabled(
                    state.isModelDownloading || state.recordingState != .idle || active && state.isModelLoaded)
            }
            if let error = state.modelError { Text(error).foregroundStyle(.red).font(.flow(12)).lineLimit(3) }
        }
    }
}
struct ModelPicker: FlowSurface {
    let app: AppDelegate
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Whisper model").heading(15)
            ModelList(app: app, compact: true, close: close)
            Button("Manage models", systemImage: "slider.horizontal.3") {
                close()
                app.settings(.transcription)
            }.padding(6)
        }.padding(14).frame(width: 290).background(Flow.paper)
    }
}
struct AppearanceView: FlowSurface {
    let app: AppDelegate
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "Appearance") {
                if let previous = state.previousLook {
                    Button {
                        state.waveformAccentHex = previous.hex
                        state.waveformStyle = previous.style
                    } label: {
                        HStack(spacing: 7) {
                            Circle().fill(Color(hex: previous.hex)).frame(width: 10, height: 10)
                            Text("Previous look")
                        }
                    }.buttonStyle(FlowButton()).help("Use your previous \(previous.style.displayName) waveform")
                }
                Button("Reset appearance", systemImage: "arrow.counterclockwise") {
                    state.waveformAccentHex = WaveformAccent.defaultHex
                    state.waveformStyle = .silk
                }.buttonStyle(FlowButton())
            }
            ZStack(alignment: .bottomLeading) {
                RecorderBackdrop(color: state.waveformAccent)
                ReactiveWaveform(
                    style: state.waveformStyle, color: state.waveformAccent, height: 138, synthetic: true,
                    still: !state.homeVisible)
                Text(state.waveformStyle.displayName).font(.flow(12)).foregroundStyle(.white).padding(16)
            }.frame(height: 156).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .topTrailing) {
                    FlowIcon("arrow.up.left.and.arrow.down.right", "See in recorder", dark: true) { app.open(.home) }
                        .foregroundStyle(.white).padding(10)
                }
            HStack {
                Text("Waveform color").heading(16)
                Spacer()
                ForEach(WaveformAccent.presets, id: \.hex) { item in
                    let chosen = state.waveformAccentHex == item.hex
                    Button {
                        state.waveformAccentHex = item.hex
                    } label: {
                        Circle().fill(Color(hex: item.hex)).frame(width: 24, height: 24)
                            .overlay {
                                if chosen {
                                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .overlay(
                                Circle().stroke(chosen ? Color(hex: item.hex) : .clear, lineWidth: 1.5).padding(-3)
                            )
                            .padding(3)
                    }.help(item.name).accessibilityLabel(item.name)
                }
            }.padding(.vertical, 23)
            Text("Waveform style").heading(16)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 16) {
                ForEach(WaveformStyle.allCases) { style in
                    WavePreview(app: app, style: style)
                }
            }.padding(.vertical, 17)
            WidgetPreference(app: app)
        }
    }
}

private struct WavePreview: FlowSurface {
    let app: AppDelegate
    let style: WaveformStyle
    @State private var hover = false
    var body: some View {
        Button {
            state.waveformStyle = style
        } label: {
            VStack(spacing: 8) {
                ReactiveWaveform(
                    style: style, color: state.waveformAccent, height: 44, synthetic: true,
                    still: !hover || !state.homeVisible
                )
                .padding(9).background(Flow.coal, in: RoundedRectangle(cornerRadius: 11))
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .overlay(
                    RoundedRectangle(cornerRadius: 13).stroke(
                        state.waveformStyle == style ? state.waveformAccent : .clear, lineWidth: 2
                    ).padding(-3))
                Text(style.displayName).font(.flow(12, state.waveformStyle == style ? .semibold : .regular))
                    .foregroundStyle(state.waveformStyle == style ? Flow.ink : Flow.muted)
            }
        }.onHover { hover = $0 }
    }
}
