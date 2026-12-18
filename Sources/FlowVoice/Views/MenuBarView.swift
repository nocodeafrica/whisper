import SwiftUI

struct MenuBarView: FlowSurface {
    let app: AppDelegate
    @State private var models = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                FlowMark(size: 25).foregroundStyle(Flow.orange)
                Text("FlowVoice").heading(17)
                Spacer()
                StatusDot(color: state.canRecord ? Flow.green : Flow.orange)
                Text(state.canRecord ? "Ready" : state.statusMessage).font(.flow(12)).lineLimit(1).foregroundStyle(
                    Flow.muted)
            }.padding(9)
            action(
                state.isRecording ? "Finish dictation" : "Start dictation", state.isRecording ? "stop.fill" : "mic",
                state.holdKey.keyLabel
            ) {
                app.closePopover()
                if state.isRecording { app.finishRecording() } else { app.startDictation() }
            }.disabled(!state.canRecord && !state.isRecording)
            action(SpeechPack.pack(state.language)?.title ?? "Whisper \(state.selectedModel.title)", "cpu", "›") {
                if SpeechPack.pack(state.language) == nil { models = true } else { app.settings(.languages) }
            }
            .popover(isPresented: $models) { ModelPicker(app: app, close: { models = false }).flowTheme() }
            Divider()
            Text("Recent dictations").font(.flow(12, .medium)).foregroundStyle(Flow.muted).padding(.horizontal, 9)
            let rows = store?.fetchRecent(limit: 3) ?? []
            if rows.isEmpty { Text("No dictations yet").font(.flow(13)).foregroundStyle(Flow.muted).padding(9) }
            ForEach(rows) { row in MiniRecord(app: app, record: row) }
            Divider()
            action(
                state.liveDraft == nil ? "Show FlowVoice" : "Show live transcript", "arrow.up.left.and.arrow.down.right"
            ) { app.open(.home) }
            action("Studio", "square.and.pencil", "⌘ 4") { app.open(.studio) }
            action("Open history", "clock.arrow.circlepath") { app.open(.history) }
            action(state.showDock ? "Hide floating recorder" : "Show floating recorder", "waveform") {
                app.showWidget(!state.showDock)
            }
            action("Settings…", "gearshape", "⌘ ,") { app.open(.settings) }
            action("Quit FlowVoice", "power", "⌘ Q") { NSApp.terminate(nil) }
        }.padding(10).frame(width: 314).background(Flow.paper).flowTheme()
    }
    private func action(_ title: String, _ icon: String, _ key: String = "", _ perform: @escaping () -> Void)
        -> some View
    {
        Button(action: perform) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18)
                Text(title)
                Spacer()
                Text(key).foregroundStyle(Flow.muted).lineLimit(1)
            }.font(.flow(13, .medium)).padding(.horizontal, 9).frame(height: 31)
        }.buttonStyle(FlatButton())
    }
}
