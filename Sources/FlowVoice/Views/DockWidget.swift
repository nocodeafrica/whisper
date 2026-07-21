import SwiftUI
import Cocoa

// MARK: - Dock Widget Controller

@MainActor
final class DockWidgetController {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<DockWidgetView>?
    private weak var appState: AppState?

    private let collapsedWidth: CGFloat = 140
    private let collapsedHeight: CGFloat = 40
    private let expandedWidth: CGFloat = 340
    private let expandedHeight: CGFloat = 420
    private let bottomPadding: CGFloat = 12

    func show(
        appState: AppState,
        onRecord: @escaping () -> Void,
        onStop: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onRetry: @escaping (TranscriptionRecord) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.appState = appState
        if panel != nil {
            panel?.orderFront(nil)
            return
        }

        let dockView = DockWidgetView(
            appState: appState,
            onRecord: onRecord,
            onStop: onStop,
            onCancel: onCancel,
            onRetry: onRetry,
            onToggleExpand: { [weak self] expanded in
                self?.animateResize(expanded: expanded)
            },
            onDismiss: onDismiss
        )
        let hosting = NSHostingView(rootView: dockView)
        hosting.frame = NSRect(x: 0, y: 0, width: collapsedWidth, height: collapsedHeight)

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = screenFrame.midX - collapsedWidth / 2
        let y = screenFrame.minY + bottomPadding

        let panel = NSPanel(
            contentRect: NSRect(x: x, y: y, width: collapsedWidth, height: collapsedHeight),
            styleMask: [.nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.contentView = hosting

        panel.orderFront(nil)

        self.panel = panel
        self.hostingView = hosting
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        appState?.isDockExpanded = false
    }

    /// Show or hide the panel without destroying it
    func setVisible(_ visible: Bool) {
        if visible {
            panel?.orderFront(nil)
        } else {
            panel?.orderOut(nil)
        }
    }

    private func animateResize(expanded: Bool) {
        guard let panel else { return }

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetWidth = expanded ? expandedWidth : collapsedWidth
        let targetHeight = expanded ? expandedHeight : collapsedHeight
        let x = screenFrame.midX - targetWidth / 2
        let y = screenFrame.minY + bottomPadding

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(
                NSRect(x: x, y: y, width: targetWidth, height: targetHeight),
                display: true
            )
        }
    }

    /// Expand programmatically (e.g. when transcription finishes)
    func expand() {
        guard let appState, !appState.isDockExpanded else { return }
        appState.isDockExpanded = true
        panel?.orderFront(nil)
        animateResize(expanded: true)
    }
}

// MARK: - Dock Widget View

struct DockWidgetView: View {
    @Bindable var appState: AppState
    var onRecord: () -> Void
    var onStop: () -> Void
    var onCancel: () -> Void
    var onRetry: (TranscriptionRecord) -> Void
    var onToggleExpand: (Bool) -> Void
    var onDismiss: () -> Void

    @State private var copiedId: UUID?

    private var accentColor: Color {
        switch appState.recordingState {
        case .recording:
            return Color(red: 0.2, green: 0.85, blue: 0.4)
        case .transcribing, .enhancing:
            return Color(red: 0.6, green: 0.4, blue: 0.9)
        case .inserting:
            return Color(red: 0.2, green: 0.85, blue: 0.4)
        case .error:
            return Color.red
        case .idle:
            return Color(white: 0.45)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if appState.isDockExpanded {
                expandedContent
            }
            collapsedBar
        }
        .frame(
            width: appState.isDockExpanded ? 340 : 140,
            height: appState.isDockExpanded ? 420 : 40
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: appState.isDockExpanded)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: appState.recordingState)
    }

    // MARK: - Collapsed Bar (always visible at bottom)

    private var collapsedBar: some View {
        HStack(spacing: 6) {
            if appState.recordingState == .recording {
                // Cancel button
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                // Audio visualizer
                LinearAudioVisualizer(audioLevel: appState.audioLevel, color: accentColor)
                    .frame(height: 20)

                Spacer(minLength: 0)

                // Stop button
                Button(action: onStop) {
                    Image(systemName: "square.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            } else if appState.isProcessing {
                // Processing state
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(accentColor)
                    Text(processingLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            } else {
                // Idle state - mic button + expand + dismiss
                Button(action: onRecord) {
                    HStack(spacing: 6) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(appState.isModelLoaded ? .white : .white.opacity(0.4))
                        Text("Record")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(appState.isModelLoaded ? .white.opacity(0.9) : .white.opacity(0.4))
                    }
                }
                .buttonStyle(.plain)
                .disabled(!appState.isModelLoaded)

                Spacer(minLength: 0)

                // History badge + expand toggle
                Button {
                    appState.isDockExpanded.toggle()
                    onToggleExpand(appState.isDockExpanded)
                } label: {
                    HStack(spacing: 3) {
                        if !appState.transcriptionHistory.isEmpty {
                            Text("\(appState.transcriptionHistory.count)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.6))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Capsule())
                        }
                        Image(systemName: appState.isDockExpanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }
                .buttonStyle(.plain)

                // Dismiss button
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: appState.isDockExpanded ? 340 : 140, height: 40)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.88))
                .shadow(color: accentColor.opacity(0.25), radius: 8, x: 0, y: 2)
        )
        .overlay(
            Capsule()
                .stroke(
                    accentColor.opacity(appState.isRecording ? 0.6 + Double(appState.audioLevel) * 0.4 : 0.2),
                    lineWidth: appState.isRecording ? 1.5 + CGFloat(appState.audioLevel) * 1.5 : 0.5
                )
        )
    }

    private var processingLabel: String {
        switch appState.recordingState {
        case .transcribing: return "Transcribing..."
        case .enhancing: return "Enhancing..."
        case .inserting: return "Inserted!"
        default: return ""
        }
    }

    // MARK: - Expanded Content (history panel)

    private var expandedContent: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Recent Transcriptions")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))

                Spacer()

                if !appState.transcriptionHistory.isEmpty {
                    Button {
                        appState.clearHistory()
                    } label: {
                        Text("Clear All")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                }

                // Close expanded panel
                Button {
                    appState.isDockExpanded = false
                    onToggleExpand(false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.4))
                        .frame(width: 20, height: 20)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // History list
            if appState.transcriptionHistory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 24))
                        .foregroundColor(.white.opacity(0.15))
                    Text("No transcriptions yet")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.3))
                    Text("Press Record or use your hotkey")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.2))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 4) {
                        ForEach(appState.transcriptionHistory) { record in
                            historyItemView(record)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            }
        }
        .frame(width: 340, height: 380)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black.opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
        )
        .padding(.bottom, 4)
    }

    // MARK: - History Item

    private func historyItemView(_ record: TranscriptionRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // Text content
            Text(record.text)
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(.white.opacity(0.85))
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Metadata + actions
            HStack(spacing: 8) {
                // Timestamp
                Text(record.date, style: .relative)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.3))

                if record.wasEnhanced {
                    Text("Enhanced")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.purple.opacity(0.7))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.purple.opacity(0.15))
                        .clipShape(Capsule())
                }

                if record.status == .failed {
                    Text("Failed")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.red.opacity(0.7))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.red.opacity(0.15))
                        .clipShape(Capsule())
                }

                Spacer()

                // Retry button (for failed transcriptions)
                if record.status == .failed {
                    Button {
                        onRetry(record)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 9))
                            Text("Retry")
                                .font(.system(size: 9, weight: .medium))
                        }
                        .foregroundColor(.orange.opacity(0.8))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.1))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // Copy button
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(record.text, forType: .string)
                    copiedId = record.id
                    // Reset after a moment
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copiedId == record.id {
                            copiedId = nil
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copiedId == record.id ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9))
                        Text(copiedId == record.id ? "Copied" : "Copy")
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundColor(copiedId == record.id ? .green.opacity(0.8) : .white.opacity(0.5))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(copiedId == record.id ? 0.08 : 0.05))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(record.status == .failed ? 0.04 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    record.status == .failed ? Color.red.opacity(0.15) : Color.white.opacity(0.04),
                    lineWidth: 0.5
                )
        )
    }
}
