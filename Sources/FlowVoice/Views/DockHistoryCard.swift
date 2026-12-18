import SwiftUI

struct MiniRecord: FlowSurface {
    let app: AppDelegate
    let record: TranscriptionRecord
    var dark = false
    var body: some View {
        HStack(spacing: 4) {
            Button {
                app.edit(record)
            } label: {
                HStack(spacing: 9) {
                    AppBadge(name: record.appName, size: 27)
                    Text(record.preferredText).multilineTextAlignment(.leading).lineLimit(dark ? 2 : 1)
                        .font(.flow(13)).frame(maxWidth: .infinity, alignment: .leading)
                }.padding(7)
            }.buttonStyle(FlatButton(dark: dark))
            if record.status == .failed {
                FlowIcon("arrow.clockwise", "Record again", size: 13, dark: dark, action: app.startDictation)
            }
            CopyButton(text: record.preferredText, dark: dark)
        }
    }
}

struct DockHistoryCard: FlowSurface {
    let app: AppDelegate
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Recent dictations").font(.flow(14, .semibold))
                Spacer()
                FlowIcon("xmark", "Close history", size: 13, dark: true) { app.expandDock(false) }
            }
            let rows = store?.fetchRecent(limit: 3) ?? []
            if rows.isEmpty {
                Spacer()
                Text("No dictations yet").foregroundStyle(.secondary)
            }
            ForEach(rows) { row in MiniRecord(app: app, record: row, dark: true) }
            Spacer(minLength: 0)
            HStack {
                Button("Open history  →") { app.open(.history) }.foregroundStyle(Color(hex: "#FF976C"))
                Spacer()
                Button("Show FlowVoice") { app.open(.home) }
            }.padding(.horizontal, 6)
        }.padding(15).frame(width: 338, height: 278)
            .background(Flow.coal.opacity(0.98), in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.19)))
            .shadow(color: .black.opacity(0.24), radius: 6, y: 4)
    }
}
