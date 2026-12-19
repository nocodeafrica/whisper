import SwiftUI

struct LiveTranscriptView: FlowSurface {
    let app: AppDelegate
    let draft: TranscriptDraft
    @State private var following = true

    private var detail: String {
        let behind = max(0, state.capturedSamples - draft.cursor) / SpeechWindow.rate
        if draft.missing > 0 { return "\(draft.missing) to retry" }
        if behind >= 9 { return "\(Flow.duration(Double(behind))) behind" }
        if draft.cursor == 0 { return "Listening…" }
        return "Saved through \(Flow.duration(Double(draft.cursor)/Double(SpeechWindow.rate)))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Text(state.isRecovering ? "Recovering transcript" : "Live transcript").heading()
                Spacer()
                StatusDot(color: draft.missing > 0 ? Flow.orange : Flow.green)
                Text(detail).font(.flow(12, .medium)).foregroundStyle(Flow.muted)
                if !draft.parts.isEmpty {
                    Button {
                        following.toggle()
                    } label: {
                        Label(
                            following ? "Following" : "Follow live",
                            systemImage: following ? "arrow.down.to.line" : "arrow.down"
                        )
                        .padding(.horizontal, 9).frame(height: 29)
                    }.buttonStyle(FlatButton()).font(.flow(12, .medium)).foregroundStyle(
                        following ? Flow.text : Flow.orange
                    )
                    .help(following ? "Pause automatic scrolling" : "Scroll to the latest words")
                    FlowIcon("square.on.square", "Copy transcript so far") { app.copy(draft.text) }
                }
            }.frame(height: 32)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        ForEach(draft.parts.indices, id: \.self) { i in
                            let part = draft.parts[i]
                            if part.text != "" {
                                HStack(alignment: .firstTextBaseline, spacing: 16) {
                                    let start = i == 0 ? 0 : draft.parts[i - 1].end
                                    Text(Flow.duration(Double(start) / Double(SpeechWindow.rate)))
                                        .font(.system(size: 12, design: .monospaced)).foregroundStyle(Flow.muted)
                                    Text(draft.phrase(at: i)).font(.flow(15)).lineSpacing(4)
                                        .foregroundStyle(part.text == nil ? Flow.orange : Flow.ink)
                                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        if draft.parts.allSatisfy({ $0.text == "" }) {
                            Label("Your words will appear here every few seconds.", systemImage: "waveform")
                                .foregroundStyle(Flow.muted).font(.flow(14))
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.padding(18)
                }.frame(height: 175)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Flow.line))
                    .onAppear { scroll.scrollTo("end", anchor: .bottom) }
                    .onChange(of: draft.cursor) { _, _ in if following { scroll.scrollTo("end", anchor: .bottom) } }
                    .onChange(of: following) { _, value in if value { scroll.scrollTo("end", anchor: .bottom) } }
            }
            if !state.studio.english.translated.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Live English · Preview", systemImage: "character.bubble").font(.flow(12, .semibold))
                        .foregroundStyle(Flow.orange)
                    Text(String(state.studio.english.translated.suffix(380))).textSelection(.enabled).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(
                    Flow.side, in: RoundedRectangle(cornerRadius: 14))
            }
            if state.studio.liveWarning {
                Text("Local assistant paused. The original is still recording.").font(.flow(12)).foregroundStyle(
                    Flow.muted)
            }
            Label(
                (draft.isConversation && state.preserveConversation) || state.isRecovering
                    ? "Saving the full transcript on this Mac. Voice commands and cloud cleanup are off."
                    : "Audio stays on this Mac until the transcript is saved or you discard the draft.",
                systemImage: "lock"
            ).font(.flow(12)).foregroundStyle(Flow.muted)
        }.padding(.top, 24).id(draft.id)
    }
}

struct RecordingDrafts: FlowSurface {
    let app: AppDelegate
    @State private var removing: InterruptedRecording?
    var body: some View {
        let items = state.recoverable.filter { $0.id != state.liveDraft?.id }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: "arrow.clockwise.circle").foregroundStyle(Flow.orange)
                    Text("Unfinished recordings").heading(17)
                }
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(
                                "\(item.draft.date.formatted(date:.abbreviated,time:.shortened))  ·  \(Flow.duration(item.duration))"
                            )
                            .font(.flow(13, .semibold))
                            Text("\(Flow.languageName(item.draft.language)) · \(item.draft.model == .fluidMini ? "Fluid Speech Mini" : "Earlier recording")")
                                .font(.flow(12)).foregroundStyle(Flow.muted)
                            if item.hasText {
                                Text(item.draft.text).font(.flow(13)).lineLimit(2).foregroundStyle(Flow.text)
                                    .textSelection(.enabled)
                            } else {
                                Text("Audio saved on this Mac").font(.flow(13)).foregroundStyle(Flow.muted)
                            }
                            let remaining = max(0, item.samples - item.draft.cursor)
                            Text(
                                item.draft.missing > 0
                                    ? "\(item.draft.missing) sections to retry"
                                    : remaining == 0
                                        ? "Ready to save to History"
                                        : "\(Flow.duration(Double(remaining)/Double(SpeechWindow.rate))) left to transcribe"
                            )
                            .font(.flow(12)).foregroundStyle(Flow.muted)
                        }
                        Spacer(minLength: 0)
                        if item.hasText { CopyButton(text: item.draft.text) }
                        Button(item.draft.missing > 0 ? "Retry" : "Finish") { app.retry(item) }
                            .buttonStyle(FlowButton(primary: true))
                            .disabled(!state.canRecord || item.samples == 0 || !item.draft.canResumeWithFluid)
                            .help(item.draft.canResumeWithFluid
                                  ? "Finish with Fluid Speech Mini"
                                  : "This recording uses a language Fluid Speech Mini cannot transcribe. Export its audio to continue elsewhere.")
                        Menu {
                            Button("Export audio…", systemImage: "waveform") { app.exportRecording(item) }.disabled(
                                item.samples == 0)
                            Button("Discard recording…", systemImage: "trash", role: .destructive) { removing = item }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 26, height: 26)
                        }
                        .flowMenu().tint(Flow.muted).accessibilityLabel("Recording options")
                    }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Flow.line))
                }
            }
            .padding(.vertical, 16)
            .alert(
                "Discard this recording?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
            ) { item in
                Button("Discard", role: .destructive) { app.discardRecording(item) }
                Button("Keep", role: .cancel) {}
            } message: { _ in
                Text("This permanently deletes the saved audio and draft transcript.")
            }
        }
    }
}
