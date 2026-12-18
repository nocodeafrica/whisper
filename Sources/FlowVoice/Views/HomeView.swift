import SwiftUI

struct HomeView: FlowSurface {
    let app: AppDelegate
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                HStack(spacing: 12) {
                    let hour = Calendar.current.component(.hour, from: context.date)
                    let greeting = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
                    let name = state.displayName
                    Text(name.isEmpty ? greeting : "\(greeting), \(name)")
                        .heading(29).lineLimit(1).minimumScaleFactor(0.74)
                    Image(systemName: hour < 18 ? "sunrise.fill" : "moon.stars.fill")
                        .font(.system(size: 25)).foregroundStyle(Flow.orange)
                    Spacer()
                    SearchButton(app: app)
                }.frame(height: 101)
            }
            Recorder(app: app)
            StudioBar(app: app)
            if let draft = state.liveDraft {
                if draft.plan?.purpose == .meeting { MeetingPanel(app: app) }
                LiveTranscriptView(app: app, draft: draft)
            }
            RecordingDrafts(app: app)
            HStack {
                Text("Recent dictations").heading()
                Spacer()
                Button {
                    app.open(.history)
                } label: {
                    HStack {
                        Text("View all")
                        Image(systemName: "arrow.right")
                    }.padding(7)
                }.buttonStyle(FlatButton()).foregroundStyle(Flow.text).font(.flow(13, .medium))
            }.padding(.top, 31).padding(.bottom, 6)
            let rows = store?.fetchRecent(limit: 3) ?? []
            if store == nil || store?.saveFailed == true {
                FlowNote(
                    text: "History is unavailable. Copy any text you want to keep before closing FlowVoice.",
                    icon: "exclamationmark.triangle")
            }
            if rows.isEmpty {
                EmptyRecords(
                    title: "Your dictations will appear here",
                    message: "Start above or hold \(state.holdKey.keyLabel) while typing in another app.")
            } else {
                ForEach(rows) { record in
                    if record.id != rows.first?.id { Rectangle().fill(Flow.line).frame(height: 1) }
                    HistoryRow(app: app, record: record)
                }
            }
        }
    }
}

struct RecordTimer: View {
    let start: Date
    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { now in
            Text(Flow.duration(now.date.timeIntervalSince(start))).font(
                .system(size: 13, weight: .medium, design: .monospaced))
        }
    }
}

struct RecorderBackdrop: View {
    let color: Color
    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let bounds = Path(CGRect(origin: .zero, size: size))
            ctx.fill(
                bounds,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#1E1E1E"), Color(hex: "#141415"), Flow.coal]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            ctx.scaleBy(x: 1, y: 0.43)
            let focus = CGPoint(x: center.x, y: center.y / 0.43)
            ctx.fill(
                Path(CGRect(x: 0, y: 0, width: size.width, height: size.height / 0.43)),
                with: .radialGradient(
                    Gradient(colors: [color.opacity(0.16), color.opacity(0)]),
                    center: focus, startRadius: 0, endRadius: size.width * 0.52))
            ctx.scaleBy(x: 1, y: 1 / 0.43)
            for y in stride(from: CGFloat(10), to: size.height, by: 16) {
                let fade = max(0, 1 - abs(y - center.y) / center.y)
                for x in stride(from: CGFloat(10), to: size.width, by: 16) {
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: 1.65, height: 1.65)),
                        with: .color(.white.opacity(0.15 * fade)))
                }
            }
        }.accessibilityHidden(true)
    }
}

struct Recorder: FlowSurface {
    let app: AppDelegate
    private var busy: Bool { state.isRecording || state.isProcessing }

    var body: some View {
        ZStack {
            RecorderBackdrop(color: state.waveformAccent)
            ReactiveWaveform(
                style: state.waveformStyle, audioLevel: state.audioLevel,
                color: state.waveformAccent, height: busy ? 118 : 175, synthetic: !busy, still: !state.homeVisible
            )
            .offset(y: busy ? -30 : -6)
            if busy && !state.currentTranscript.isEmpty {
                Text(String(state.currentTranscript.suffix(140))).lineLimit(1).truncationMode(.head).font(.flow(16))
                    .padding(.horizontal, 32).offset(y: 50)
            }
            VStack {
                HStack(spacing: 10) {
                    let color =
                        state.isRecording ? Color(hex: "#FF6643") : state.canRecord ? Color(hex: "#50DF9B") : .orange
                    StatusDot(color: color).background(Circle().fill(color.opacity(0.14)).padding(-4)).padding(
                        .leading, 3)
                    Text(
                        state.canRecord
                            ? (state.studio.region.missing(state.language) ? "Speech pack needed" : "Ready to dictate")
                            : state.statusMessage
                    )
                    .font(.flow(14, .medium)).lineLimit(1).help(state.statusMessage)
                    if state.isRecording, let start = state.recordingStartTime { RecordTimer(start: start) }
                    Spacer(minLength: 12)
                    if !busy { DevicePicker(app: app) }
                }
                Spacer()
                HStack(spacing: 15) {
                    if state.isRecording {
                        Button(action: app.finishRecording) { Label("Finish", systemImage: "stop.fill") }
                            .buttonStyle(FlowButton(primary: true, record: true))
                        Button(action: app.cancelRecording) {
                            HStack {
                                Text(state.protectDraft ? "Keep draft" : "Cancel")
                                KeyCap(key: "esc", dark: true)
                            }
                        }.keyboardShortcut(.cancelAction)
                    } else if state.isProcessing || state.isModelDownloading {
                        ProgressView().controlSize(.small).colorScheme(.dark)
                        Text(
                            state.isModelDownloading
                                ? "Preparing Whisper \(state.selectedModel.title)…" : state.statusMessage
                        )
                        .font(.flow(14, .medium)).lineLimit(1)
                    } else if state.studio.region.missing(state.language) {
                        Button("Set up language") { app.settings(.languages) }.buttonStyle(
                            FlowButton(primary: true, record: true))
                    } else if !state.isModelLoaded && SpeechPack.pack(state.language) == nil {
                        Button("Retry model") { app.changeModel(to: state.selectedModel) }
                            .buttonStyle(FlowButton(primary: true, record: true))
                    } else {
                        Button(action: app.startDictation) {
                            Label(
                                state.studio.purpose == .dictate ? "Start dictation" : "Start recording",
                                systemImage: "mic"
                            ).labelStyle(.titleAndIcon)
                        }.buttonStyle(FlowButton(primary: true, record: true)).disabled(!state.canRecord)
                        Button {
                            app.open(.shortcuts)
                        } label: {
                            HStack(spacing: 6) {
                                Text("or hold").foregroundStyle(.white.opacity(0.65))
                                KeyCap(key: state.holdKey.keyLabel, dark: true).lineLimit(1)
                            }
                        }.help("Shortcuts")
                    }
                    Spacer(minLength: 5)
                    if !busy {
                        LanguagePicker(app: app)
                        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 17)
                        Menu {
                            Button("Waveform appearance") { app.open(.appearance) }
                            Button("Transcription model") { app.settings(.transcription) }
                            Button("Text enhancement") { app.settings(.enhancement) }
                            Divider()
                            Button("Settings…") { app.settings(.general) }
                        } label: {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                        }.flowMenu().help("Recording settings")
                    }
                }.font(.flow(13))
            }.padding(.horizontal, 25).padding(.vertical, 24)
        }.foregroundStyle(.white).tint(.white.opacity(0.85)).frame(height: 270).clipShape(
            RoundedRectangle(cornerRadius: 19)
        )
        .shadow(color: .black.opacity(0.1), radius: 6, y: 4)
    }
}

struct DevicePicker: FlowSurface {
    let app: AppDelegate
    var body: some View {
        @Bindable var s = state
        Menu {
            Picker("Microphone", selection: $s.microphoneUID) {
                Text("System default").tag("")
                ForEach(state.microphones) { Text($0.name).tag($0.id) }
            }.pickerStyle(.inline)
            Divider()
            Button("Refresh inputs", action: app.refreshMicrophones)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "mic")
                Text(
                    state.microphoneName.count > 31
                        ? String(state.microphoneName.prefix(28)) + "…" : state.microphoneName
                ).lineLimit(1).truncationMode(.middle)
            }.font(.flow(13))
        }.flowMenu(indicator: true).disabled(state.isRecording || state.isProcessing)
    }
}

struct LanguagePicker: FlowSurface {
    let app: AppDelegate
    var body: some View {
        @Bindable var s = state
        Menu {
            Picker("Whisper", selection: $s.language) {
                ForEach(Flow.languages.filter { SpeechPack.pack($0.0) == nil && $0.0 != "sw" && $0.0 != "af" }, id: \.0)
                { Text($0.1).tag($0.0) }
            }.pickerStyle(.inline)
            Divider()
            Section("South Africa") {
                Picker("South Africa", selection: $s.language) {
                    Text("Afrikaans" + (state.studio.region.missing("af-omni") ? " ↓" : "")).tag("af-omni")
                    ForEach(SpeechPack.allCases.filter { $0 != .omni }.flatMap(\.languages), id: \.0) { item in
                        Text(item.1 + (state.studio.region.missing(item.0) ? " ↓" : "")).tag(item.0)
                    }
                }.pickerStyle(.inline)
            }
            Section("More African languages · Experimental") {
                Picker("East Africa", selection: $s.language) {
                    ForEach(SpeechPack.omni.languages.filter { ["ny", "yao", "sw-omni"].contains($0.0) }, id: \.0) {
                        item in
                        Text(item.1 + (state.studio.region.missing(item.0) ? " ↓" : "")).tag(item.0)
                    }
                }.pickerStyle(.inline)
            }
            Menu("Other speech models") {
                Picker("Speech model", selection: $s.language) {
                    Text("Afrikaans · Whisper").tag("af")
                    Text("Kiswahili · Whisper").tag("sw")
                    ForEach(
                        SpeechPack.omni.languages.filter {
                            $0.0.hasSuffix("-omni") && $0.0 != "sw-omni" && $0.0 != "af-omni"
                        }, id: \.0
                    ) { Text($0.1 + " · Omni").tag($0.0) }
                }.pickerStyle(.inline)
            }
            Divider()
            Button("Languages & translation…") { app.settings(.languages) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "globe")
                Text(Flow.languageName(state.language))
            }.font(.flow(13))
        }.flowMenu(indicator: true).disabled(state.isRecording || state.isProcessing)
    }
}
