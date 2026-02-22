import SwiftUI
import Cocoa

// MARK: - Floating Panel Window

final class FloatingPanelController {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<FloatingPanelView>?

    func show(appState: AppState) {
        if panel != nil {
            panel?.orderFront(nil)
            return
        }

        let position = SettingsManager.shared.floatingPanelPosition

        let panelView = FloatingPanelView(appState: appState)
        let hosting = NSHostingView(rootView: panelView)
        hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 80)

        let panel = NSPanel(
            contentRect: NSRect(x: position.x, y: position.y, width: 320, height: 80),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentView = hosting

        panel.orderFront(nil)

        self.panel = panel
        self.hostingView = hosting
    }

    func hide() {
        if let panel {
            SettingsManager.shared.floatingPanelPosition = panel.frame.origin
        }
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
    }

    func updateSize(height: CGFloat) {
        guard let panel else { return }
        var frame = panel.frame
        frame.size.height = max(80, height)
        panel.setFrame(frame, display: true, animate: true)
    }
}

// MARK: - Floating Panel SwiftUI View

struct FloatingPanelView: View {
    let appState: AppState

    var body: some View {
        VStack(spacing: 8) {
            // Status indicator
            HStack(spacing: 10) {
                recordingIndicator
                statusText
                Spacer()
                modeIndicator
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            // Waveform or transcript preview
            if appState.isRecording {
                AudioWaveformView()
                    .frame(height: 24)
                    .padding(.horizontal, 16)
            }

            // Transcript preview
            if !appState.currentTranscript.isEmpty {
                Text(appState.currentTranscript)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            Spacer(minLength: 0)
        }
        .padding(.bottom, 8)
        .frame(width: 320, minHeight: 80)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private var recordingIndicator: some View {
        Circle()
            .fill(indicatorColor)
            .frame(width: 10, height: 10)
            .shadow(color: indicatorColor.opacity(0.6), radius: appState.isRecording ? 4 : 0)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: appState.isRecording)
    }

    @ViewBuilder
    private var statusText: some View {
        Text(statusString)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(.primary)
    }

    @ViewBuilder
    private var modeIndicator: some View {
        if appState.dictationMode == .command {
            Text("CMD")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.purple.opacity(0.2))
                )
                .foregroundStyle(.purple)
        }
    }

    private var indicatorColor: Color {
        switch appState.recordingState {
        case .idle: return .gray
        case .recording: return .red
        case .transcribing: return .orange
        case .enhancing: return .blue
        case .inserting: return .green
        }
    }

    private var statusString: String {
        switch appState.recordingState {
        case .idle: return "Ready"
        case .recording:
            return appState.dictationMode == .command ? "Listening (Command)..." : "Listening..."
        case .transcribing: return "Transcribing..."
        case .enhancing: return "Enhancing..."
        case .inserting: return "Done"
        }
    }
}

// MARK: - Audio Waveform View

struct AudioWaveformView: View {
    @State private var animating = false

    private let barCount = 20

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<barCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.red.opacity(0.6))
                    .frame(width: 3, height: barHeight(for: index))
                    .animation(
                        .easeInOut(duration: 0.3 + Double.random(in: 0...0.3))
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.05),
                        value: animating
                    )
            }
        }
        .onAppear { animating = true }
        .onDisappear { animating = false }
    }

    private func barHeight(for index: Int) -> CGFloat {
        if animating {
            return CGFloat.random(in: 4...24)
        }
        return 4
    }
}
