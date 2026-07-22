import SwiftUI
import Cocoa

// MARK: - Floating Panel Window

@MainActor
final class FloatingPanelController {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<FloatingPanelView>?

    func show(appState: AppState, onCancel: @escaping () -> Void, onStop: @escaping () -> Void) {
        if panel != nil {
            panel?.orderFront(nil)
            return
        }

        let panelView = FloatingPanelView(appState: appState, onCancel: onCancel, onStop: onStop)
        let hosting = NSHostingView(rootView: panelView)
        // Large transparent stage so the waveform can bloom past the visible box.
        let width: CGFloat = FloatingPanelView.stageWidth
        let height: CGFloat = FloatingPanelView.stageHeight
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)

        // Position at bottom-center of the main screen
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = screenFrame.midX - width / 2
        let y = screenFrame.minY + 40

        let panel = NSPanel(
            contentRect: NSRect(x: x, y: y, width: width, height: height),
            styleMask: [.nonactivatingPanel, .fullSizeContentView],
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
        panel.hasShadow = false
        panel.ignoresMouseEvents = false // Important so buttons are clickable!
        panel.contentView = hosting

        panel.orderFront(nil)

        self.panel = panel
        self.hostingView = hosting
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
    }

    func updateSize(height: CGFloat) {
        // No-op for fixed size
    }
}

// MARK: - Floating Panel View

struct FloatingPanelView: View {
    @Bindable var appState: AppState
    var onCancel: () -> Void
    var onStop: () -> Void

    /// Dynamic accent color based on state
    private var accentColor: Color {
        switch appState.recordingState {
        case .recording:
            return Color(red: 0.2, green: 0.85, blue: 0.4) // Green
        case .transcribing, .enhancing:
            return Color(red: 0.6, green: 0.4, blue: 0.9) // Purple
        case .inserting:
            return Color(red: 0.2, green: 0.85, blue: 0.4) // Green (success)
        case .error:
            return Color.red
        case .idle:
            return Color.gray
        }
    }

    static let stageWidth: CGFloat = 340
    static let stageHeight: CGFloat = 300

    var body: some View {
        Group {
            if appState.recordingState == .recording {
                recordingStage
            } else {
                compactPill
            }
        }
        .frame(width: Self.stageWidth, height: Self.stageHeight)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: appState.recordingState)
    }

    // Recording: a visible box with the waveform blooming past its edges on loud speech.
    private var recordingStage: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)

            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.black.opacity(0.8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(appState.waveformAccent.opacity(0.25 + Double(appState.audioLevel) * 0.45),
                                    lineWidth: 1 + CGFloat(appState.audioLevel) * 1.8)
                    )
                    .frame(width: 230, height: 132)
                    .shadow(color: appState.waveformAccent.opacity(0.4), radius: 22, y: 6)

                // Not clipped: overflow scaling lets it spill out of the box.
                ReactiveWaveform(
                    style: appState.waveformStyle,
                    audioLevel: appState.audioLevel,
                    color: appState.waveformAccent,
                    height: 112,
                    overflow: true,
                    overflowGain: 1.1
                )
                .frame(width: 206)
                .allowsHitTesting(false)
            }
            .frame(width: 230, height: 132)

            stageControls
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var stageControls: some View {
        HStack(spacing: 12) {
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Text("Listening")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))

            Button(action: onStop) {
                Image(systemName: "square.fill")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Capsule().fill(Color.black.opacity(0.88)))
        .overlay(Capsule().stroke(appState.waveformAccent.opacity(0.25), lineWidth: 1))
    }

    // Non-recording states: a compact pill centered in the transparent stage.
    private var compactPill: some View {
        centerContent
            .padding(.horizontal, 14)
            .frame(minWidth: 140, minHeight: 44)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.85))
                    .shadow(color: accentColor.opacity(0.3), radius: 8, x: 0, y: 4)
            )
            .overlay(Capsule().stroke(accentColor.opacity(0.3), lineWidth: 1))
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    @ViewBuilder
    private var centerContent: some View {
        switch appState.recordingState {
        case .recording:
            // Reactive waveform (user-selected style + accent)
            ReactiveWaveform(
                style: appState.waveformStyle,
                audioLevel: appState.audioLevel,
                color: appState.waveformAccent,
                height: 24
            )
        case .transcribing, .enhancing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .tint(accentColor)
                Text(appState.recordingState == .transcribing ? "Transcribing..." : "Enhancing...")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(1)
            }
        case .inserting:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(accentColor)
                Text("Inserted")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white)
            }
        case .error:
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(accentColor)
                Text("Error")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white)
            }
        case .idle:
            Text("Ready")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.gray)
        }
    }
}

// MARK: - NSVisualEffectView wrapper
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
