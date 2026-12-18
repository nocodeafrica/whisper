import SwiftUI

struct DockWidget: FlowSurface {
    let app: AppDelegate
    static func size(for state: AppState) -> CGSize {
        switch state.recordingState {
        case .idle: return state.isDockExpanded ? CGSize(width: 362, height: 352) : CGSize(width: 173, height: 64)
        case .recording: return CGSize(width: 272, height: 78)
        case .error: return CGSize(width: 390, height: 80)
        default: return CGSize(width: 262, height: 64)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if state.isDockExpanded && state.recordingState == .idle && !state.dockOpensBelow {
                DockHistoryCard(app: app)
            }
            Group {
                switch state.recordingState {
                case .idle: idle
                case .recording: recording
                case .transcribing, .enhancing, .inserting:
                    HStack(spacing: 10) {
                        if state.recordingState == .inserting {
                            Image(systemName: "checkmark").foregroundStyle(Flow.green)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Text(state.statusMessage).lineLimit(1)
                    }.padding(.horizontal, 18).frame(height: 44)
                        .overlay(RecorderDrag(app: app) { app.open(.home) })
                case .error:
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Flow.orange)
                        Text(state.errorMessage).lineLimit(2).font(.flow(12))
                        FlowIcon("xmark", "Dismiss", size: 12, dark: true, action: app.dismissError)
                    }.padding(.horizontal, 14).frame(height: 55)
                }
            }
            .background(
                LinearGradient(
                    colors: [Color(hex: "#2B292B"), Color(hex: "#121213")], startPoint: .topLeading,
                    endPoint: .bottomTrailing), in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    state.isRecording ? state.waveformAccent.opacity(0.72) : .white.opacity(0.22), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.32), radius: 6, y: 3)
            if state.isDockExpanded && state.recordingState == .idle && state.dockOpensBelow {
                DockHistoryCard(app: app)
            }
        }
        .font(.flow(13, .medium)).foregroundStyle(.white).buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .environment(\.colorScheme, .dark)
        .contextMenu {
            Button("Show FlowVoice") { app.open(.home) }
            Button("Reset recorder position", action: app.recenterRecorder)
            Button("Hide floating recorder") { app.showWidget(false) }
        }
    }

    var idle: some View {
        HStack(spacing: 7) {
            HStack(spacing: 14) {
                Image(systemName: "mic").font(.system(size: 16, weight: .medium))
                HStack(spacing: 2.5) {
                    ForEach(Array([5, 11, 17, 8, 13, 21, 12, 6, 14, 18, 9, 5].enumerated()), id: \.offset) {
                        _, height in
                        Capsule().fill(state.waveformAccent).frame(width: 2.4, height: CGFloat(height))
                    }
                }
            }.frame(height: 40).contentShape(Rectangle())
                .overlay(RecorderDrag(app: app, click: app.startDictation))
                .help("Click to dictate or drag to move")
                .accessibilityElement(children: .ignore).accessibilityLabel("Start dictation")
                .accessibilityAddTraits(.isButton).accessibilityAction { app.startDictation() }
            FlowIcon(state.isDockExpanded ? "chevron.down" : "chevron.up", "Recent dictations", size: 12, dark: true) {
                app.expandDock(!state.isDockExpanded)
            }
        }.padding(.leading, 17).padding(.trailing, 6).frame(height: 44)
    }

    var recording: some View {
        HStack(spacing: 9) {
            FlowIcon(
                state.protectDraft ? "tray.and.arrow.down" : "xmark",
                state.protectDraft ? "Keep draft" : "Cancel recording", size: 13, dark: true,
                action: app.cancelRecording)
            if state.dictationMode == .command {
                Image(systemName: "wand.and.stars").foregroundStyle(state.waveformAccent)
            }
            HStack(spacing: 9) {
                ReactiveWaveform(
                    style: state.waveformStyle, audioLevel: state.audioLevel, color: state.waveformAccent,
                    height: 34, overflow: true, overflowGain: 0.58
                ).frame(
                    width: state.dictationMode == .command
                        ? 66 : state.capturedSamples >= 3600 * SpeechWindow.rate ? 78 : 97)
                if let start = state.recordingStartTime { RecordTimer(start: start) }
            }.frame(height: 42).overlay(RecorderDrag(app: app) { app.open(.home) }).help(
                "Click for the live transcript or drag to move")
            Button(action: app.finishRecording) {
                Image(systemName: "stop.fill").font(.system(size: 11)).frame(width: 28, height: 28)
                    .background(Flow.orange, in: Circle())
            }.help("Finish dictation").accessibilityLabel("Finish dictation")
        }.padding(.horizontal, 10).frame(height: 47)
            .scaleEffect(1 + CGFloat(state.audioLevel) * 0.026)
    }
}
