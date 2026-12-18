import SwiftUI

struct AppBadge: View {
    let name: String?
    var size: CGFloat = 38
    @MainActor private static let cache = NSCache<NSString, NSImage>()
    private var icon: NSImage? {
        guard let name, !name.isEmpty, name != "FlowVoice" else { return nil }
        if let cached = Self.cache.object(forKey: name as NSString) { return cached }
        let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name })?.icon
        let paths = [
            "/System/Applications", "/Applications", "/System/Applications/Utilities",
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
        ]
        let url = paths.map { URL(fileURLWithPath: $0).appendingPathComponent(name + ".app") }
            .first(where: { FileManager.default.fileExists(atPath: $0.path) })
        guard let image = running ?? url.map({ NSWorkspace.shared.icon(forFile: $0.path) }) else { return nil }
        Self.cache.setObject(image, forKey: name as NSString)
        return image
    }
    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                FlowMark(size: size * 0.63).foregroundStyle(Flow.orange)
                    .frame(width: size * 0.85, height: size * 0.85)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension TranscriptionRecord {
    var source: String {
        if let appName, !appName.isEmpty { return appName }
        return "FlowVoice"
    }
}
struct CopyButton: View {
    let text: String
    var dark = false
    @State private var copied = false
    var body: some View {
        FlowIcon(copied ? "checkmark" : "square.on.square", "Copy dictation", size: 14, dark: dark) {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString(text, forType: .string)
        }.foregroundStyle(copied ? Flow.green : dark ? .white.opacity(0.8) : Flow.muted)
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(1.4))
                copied = false
            }
    }
}

struct HistoryRow: FlowSurface {
    let app: AppDelegate
    let record: TranscriptionRecord
    @State private var deleting = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                state.sheet = .record(record)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    AppBadge(name: record.appName)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 9) {
                            Text(record.source).font(.flow(14, .semibold)).foregroundStyle(Flow.ink)
                            Text(record.date, style: .time)
                            if record.duration > 0 {
                                Circle().frame(width: 3, height: 3)
                                Text(Flow.duration(record.duration))
                            }
                            if record.wasEnhanced {
                                Image(systemName: "sparkles").foregroundStyle(Flow.orange).help("Enhanced")
                            }
                            if record.isPinned {
                                Image(systemName: "pin.fill").foregroundStyle(Flow.orange).rotationEffect(.degrees(35))
                                    .help("Pinned")
                            }
                            if record.status == .failed { Text("Incomplete").foregroundStyle(Flow.orange) }
                        }.font(.flow(12, .medium)).foregroundStyle(Flow.muted).lineLimit(1)
                        Text(record.text).font(.flow(14.5)).foregroundStyle(Flow.text).lineSpacing(3)
                            .lineLimit(2).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack(spacing: 5) {
                CopyButton(text: record.text)
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).frame(
                        width: 24, height: 26)
                }.flowMenu().tint(Flow.muted).accessibilityLabel("More actions").foregroundStyle(Flow.text)
            }.offset(y: -4)
        }
        .padding(.vertical, 22).contentShape(Rectangle()).contextMenu { actions }
        .alert("Delete this dictation?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { store?.delete(record) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Edit dictation", systemImage: "pencil") { state.sheet = .record(record) }
        Button("Copy text", systemImage: "square.on.square") { app.copy(record.text) }
        if let target = app.insertTarget {
            Button("Insert into \(target.localizedName ?? "previous app")", systemImage: "arrow.turn.down.left") {
                app.reinsert(record.text, into: target)
            }
        }
        Button(record.isPinned ? "Unpin" : "Pin dictation", systemImage: record.isPinned ? "pin.slash" : "pin") {
            store?.togglePin(record)
        }
        if record.status == .failed {
            Button("Record again", systemImage: "mic", action: app.startDictation).disabled(!state.canRecord)
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { deleting = true }
    }
}

struct TranscriptEditor: FlowSurface {
    let app: AppDelegate
    let record: TranscriptionRecord
    @State private var draft = ""
    @Environment(\.dismiss) private var dismiss
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                AppBadge(name: record.appName)
                SheetTitle(title: record.source)
            }
            Text(
                "\(record.date.formatted())   ·   \(Flow.duration(record.duration))   ·   \(draft.split(whereSeparator: \.isWhitespace).count) words"
            )
            .font(.flow(12)).foregroundStyle(Flow.muted)
            TextEditor(text: $draft).scrollContentBackground(.hidden).lineSpacing(3).padding(10)
                .frame(height: 175).background(.white, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Flow.line)).accessibilityLabel("Dictation text")
            HStack(spacing: 15) {
                Button(record.isPinned ? "Unpin" : "Pin", systemImage: record.isPinned ? "pin.slash" : "pin") {
                    store?.togglePin(record)
                }
                CopyButton(text: trimmed).disabled(trimmed.isEmpty)
                if let target = app.insertTarget {
                    Button("Insert into \(target.localizedName ?? "previous app")", systemImage: "arrow.turn.down.left")
                    {
                        app.reinsert(trimmed, into: target)
                    }.disabled(trimmed.isEmpty)
                }
                Spacer()
                Button("Save changes") {
                    store?.updateText(record, to: trimmed)
                    dismiss()
                }.keyboardShortcut(.return, modifiers: .command).buttonStyle(FlowButton(primary: true)).disabled(
                    trimmed.isEmpty)
            }.font(.flow(13, .medium))
        }.frame(width: 520).onAppear { draft = record.text }
    }
}
