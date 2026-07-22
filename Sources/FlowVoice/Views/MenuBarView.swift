import SwiftUI

struct MenuBarView: View {
    let appState: AppState
    let modelManager: ModelManager
    var onOpenSettings: (() -> Void)?
    var onModelChange: ((WhisperModel) -> Void)?
    var onModelDownload: ((WhisperModel) -> Void)?
    var onOpenHistory: (() -> Void)?
    var onQuit: (() -> Void)?

    @State private var showModelPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.title3)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.blue, .purple],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Text("FlowVoice")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }
                
                Spacer()
                
                statusBadge
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider()
                .opacity(0.5)

            // Status Section
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: statusColor.opacity(0.5), radius: 2)
                    
                    Text(appState.statusMessage)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                }

                // Model selector
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            showModelPicker.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "cpu.fill")
                                .font(.system(size: 10))
                            Text(appState.selectedModel.displayName)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                            Spacer()
                            Image(systemName: showModelPicker ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    if showModelPicker {
                        VStack(spacing: 3) {
                            ForEach(WhisperModel.allCases) { model in
                                modelRow(model)
                            }
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }

                if appState.isModelDownloading {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            ProgressView(value: appState.modelDownloadProgress)
                                .progressViewStyle(.linear)
                                .tint(.blue)
                            Text("\(Int(appState.modelDownloadProgress * 100))%")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        Text("Downloading AI engine...")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()
                .opacity(0.5)

            // Shortcuts Section
            VStack(alignment: .leading, spacing: 8) {
                let hotkey = SettingsManager.shared.customHotkey
                let toggle = SettingsManager.shared.toggleHotkey

                Text("QUICK SHORTCUTS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                shortcutRow(label: "Push to Talk", shortcut: "Hold \(hotkey.shortLabel)")
                shortcutRow(label: "Toggle", shortcut: "Tap \(toggle.shortLabel)")
                shortcutRow(label: "Command", shortcut: hotkey.commandModeLabel)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()
                .opacity(0.5)

            // Transcription History
            if !appState.recentHistory.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("RECENT TRANSCRIPTIONS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear") {
                            appState.clearHistory()
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 2)

                    VStack(spacing: 4) {
                        ForEach(appState.recentHistory) { record in
                            historyRow(record)
                        }
                    }

                    Button {
                        onOpenHistory?()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath")
                            Text("Open History (\(appState.historyCount))")
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider()
                    .opacity(0.5)
            }

            // Actions Section
            VStack(spacing: 4) {
                menuActionButton("Settings...", icon: "gearshape.fill") {
                    onOpenSettings?()
                }
                
                menuActionButton("Quit FlowVoice", icon: "power", isDestructive: true) {
                    onQuit?()
                }
            }
            .padding(8)
        }
        .frame(width: 280)
        .background(.background)
    }

    @ViewBuilder
    private var statusBadge: some View {
        let (text, color) = statusBadgeInfo

        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(color.opacity(0.12))
            )
            .foregroundStyle(color)
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.2), lineWidth: 0.5)
            )
    }

    private var statusBadgeInfo: (String, Color) {
        if !appState.isModelLoaded {
            return ("No Model", .orange)
        }
        if appState.hasError {
            return ("Error", .red)
        }
        if appState.isRecording {
            return ("Live", .green)
        }
        if appState.isProcessing {
            return ("Thinking", .purple)
        }
        return ("Ready", .green)
    }

    private var statusColor: Color {
        switch appState.recordingState {
        case .idle: return appState.isModelLoaded ? .green : .orange
        case .recording: return .green
        case .transcribing, .enhancing: return .purple
        case .inserting: return .green
        case .error: return .red
        }
    }

    private func modelRow(_ model: WhisperModel) -> some View {
        let isActive = appState.selectedModel == model && appState.isModelLoaded
        let isDownloaded = modelManager.isModelDownloaded(model)
        let isCurrentlyDownloading = modelManager.isDownloading && modelManager.currentDownloadModel == model

        return Button {
            if isDownloaded {
                onModelChange?(model)
            } else {
                onModelDownload?(model)
            }
            withAnimation(.spring(response: 0.3)) {
                showModelPicker = false
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.displayName)
                        .font(.system(size: 11, weight: isActive ? .bold : .medium, design: .rounded))
                    Text(model.description)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if isCurrentlyDownloading {
                    ProgressView()
                        .controlSize(.mini)
                } else if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.green)
                } else if isDownloaded {
                    Text("Ready")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.blue)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isActive ? Color.green.opacity(0.08) : Color.primary.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isActive || isCurrentlyDownloading)
    }

    private func shortcutRow(label: String, shortcut: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.primary)
            Spacer()
            
            HStack(spacing: 4) {
                ForEach(shortcut.components(separatedBy: " + "), id: \.self) { key in
                    Text(key)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.primary.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                        )
                }
            }
        }
    }

    private func menuActionButton(
        _ title: String,
        icon: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 16)
                
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isDestructive ? .red : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func historyRow(_ record: TranscriptionRecord) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.text)
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                Text(record.date, style: .relative)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(record.text, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Copy to clipboard")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.03))
        )
    }
}
