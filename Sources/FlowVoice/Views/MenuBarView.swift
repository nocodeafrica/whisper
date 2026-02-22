import SwiftUI

struct MenuBarView: View {
    let appState: AppState
    let modelManager: ModelManager
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Image(systemName: "waveform.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.blue)
                Text("FlowVoice")
                    .font(.headline)
                Spacer()
                statusBadge
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            // Status
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(appState.statusMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                if appState.isModelLoaded {
                    HStack {
                        Image(systemName: "cpu")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("Model: \(appState.selectedModel.displayName)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                if appState.isModelDownloading {
                    HStack {
                        ProgressView(value: appState.modelDownloadProgress)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: .infinity)
                        Text("\(Int(appState.modelDownloadProgress * 100))%")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // Quick info
            VStack(alignment: .leading, spacing: 4) {
                shortcutRow(
                    label: "Dictate",
                    shortcut: appState.activationMode == .pushToTalk ? "Hold Fn" : "Tap Fn"
                )
                shortcutRow(label: "Command", shortcut: "Fn + C")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // Actions
            VStack(spacing: 0) {
                menuButton("Settings...", icon: "gear") {
                    onOpenSettings?()
                }
                menuButton("Quit FlowVoice", icon: "power", role: .destructive) {
                    onQuit?()
                }
            }
        }
        .frame(width: 260)
    }

    @ViewBuilder
    private var statusBadge: some View {
        let (text, color) = statusBadgeInfo

        Text(text)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(color.opacity(0.15))
            )
            .foregroundStyle(color)
    }

    private var statusBadgeInfo: (String, Color) {
        if !appState.isModelLoaded {
            return ("No Model", .orange)
        }
        if appState.isRecording {
            return ("Recording", .red)
        }
        if appState.isProcessing {
            return ("Processing", .blue)
        }
        return ("Ready", .green)
    }

    private var statusColor: Color {
        switch appState.recordingState {
        case .idle: return appState.isModelLoaded ? .green : .orange
        case .recording: return .red
        case .transcribing, .enhancing: return .blue
        case .inserting: return .green
        }
    }

    private func shortcutRow(label: String, shortcut: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Text(shortcut)
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.gray.opacity(0.12))
                )
                .foregroundStyle(.secondary)
        }
    }

    private func menuButton(
        _ title: String,
        icon: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            HStack {
                Image(systemName: icon)
                    .frame(width: 16)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
