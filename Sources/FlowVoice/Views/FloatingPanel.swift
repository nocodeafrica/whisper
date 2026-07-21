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
        let width: CGFloat = 160
        let height: CGFloat = 44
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

    var body: some View {
        HStack(spacing: 8) {
            // Cancel Button
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.15))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(appState.recordingState == .recording ? 1.0 : 0.0)
            
            Spacer(minLength: 0)
            
            // Center Content
            centerContent
                .frame(maxWidth: .infinity, alignment: .center)
            
            Spacer(minLength: 0)
            
            // Stop/Finish Button
            Button(action: onStop) {
                Image(systemName: "square.fill")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.15))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(appState.recordingState == .recording ? 1.0 : 0.0)
        }
        .padding(.horizontal, 8)
        .frame(width: 160, height: 44)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.85))
                .shadow(color: accentColor.opacity(0.3), radius: 8, x: 0, y: 4)
        )
        // Outer border
        .overlay(
            Capsule()
                .stroke(
                    accentColor.opacity(appState.isRecording ? 0.6 + Double(appState.audioLevel) * 0.4 : 0.3),
                    lineWidth: appState.isRecording ? 1.5 + CGFloat(appState.audioLevel) * 1.5 : 1
                )
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: appState.recordingState)
    }

    @ViewBuilder
    private var centerContent: some View {
        switch appState.recordingState {
        case .recording:
            // Linear Audio Visualizer
            LinearAudioVisualizer(audioLevel: appState.audioLevel, color: accentColor)
                .frame(height: 24)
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

// MARK: - Linear Audio Visualizer

struct LinearAudioVisualizer: View {
    var audioLevel: Float
    var color: Color
    
    private let barCount = 7
    private let spacing: CGFloat = 4
    
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let level = CGFloat(audioLevel)
            
            HStack(spacing: spacing) {
                ForEach(0..<barCount, id: \.self) { i in
                    // Organic wave motion
                    let wave = sin(CGFloat(i) * 1.2 + CGFloat(time) * 8.0) * 0.5 + 0.5
                    // Height responds to audio level combined with the wave
                    let height = max(4, level * 20 * wave + level * 8)
                    
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: 4, height: min(24, height))
                }
            }
            .frame(height: 24, alignment: .center)
            .animation(.linear(duration: 0.1), value: level)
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
