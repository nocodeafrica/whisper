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
                        if state.studio.processing.contains(record.id) {
                            Label("Working locally…", systemImage: "sparkles").font(.flow(12)).foregroundStyle(
                                Flow.orange)
                        } else if state.studio.failures[record.id] != nil {
                            Label("Original saved · Review", systemImage: "exclamationmark.circle").font(.flow(12))
                                .foregroundStyle(Flow.orange)
                        } else if record.english != nil || record.studioOutput != nil || record.plan?.translate == true
                        {
                            let from = Flow.languageName(record.spokenLanguage ?? "auto")
                            Text(
                                [
                                    record.studioOutput == nil ? nil : record.plan?.title ?? "Draft",
                                    record.english != nil ? from + " → English" : from,
                                ].compactMap { $0 }.joined(separator: "   ·   ")
                            )
                            .font(.flow(12, .medium)).foregroundStyle(Flow.orange)
                        }
                        Text(record.preferredText).font(.flow(14.5)).foregroundStyle(Flow.text).lineSpacing(3)
                            .lineLimit(2).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack(spacing: 5) {
                CopyButton(text: record.preferredText)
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
        Button("Copy text", systemImage: "square.on.square") { app.copy(record.preferredText) }
        if record.original != nil { Button("Copy original") { app.copy(record.sourceText) } }
        if let target = app.insertTarget {
            Button("Insert into \(target.localizedName ?? "previous app")", systemImage: "arrow.turn.down.left") {
                app.reinsert(record.preferredText, into: target)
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
    enum Version: String {
        case text = "Text"
        case original = "Original"
        case english = "English"
        case draft = "Draft"
        case marks = "Marks"
        case check = "Verify"
    }
    let app: AppDelegate
    let record: TranscriptionRecord
    @State private var draft = ""
    @State private var selected: Version = .text
    @State private var selectedMark = 0
    @State private var feedback = ""
    @Environment(\.dismiss) private var dismiss
    private var busy: Bool { state.studio.processing.contains(record.id) }
    private var versions: [Version] {
        var options: [Version] = [.text]
        if record.original != nil { options.append(.original) }
        if record.english != nil || (record.plan?.translate == true && record.spokenLanguage != "en") {
            options.append(.english)
        }
        if record.studioOutput != nil { options.append(.draft) }
        if record.visualNotes != nil { options.append(.marks) }
        if record.studioOutput != nil { options.append(.check) }
        return options
    }
    private var value: String {
        switch selected {
        case .original: record.sourceText
        case .english: record.english ?? ""
        case .draft, .check, .marks: record.studioOutput ?? ""
        case .text: draft.trimmed
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                AppBadge(name: record.appName)
                SheetTitle(
                    title: record.plan?.purpose == .dictate ? record.source : record.plan?.title ?? record.source)
            }
            HStack {
                Text(record.date, style: .date)
                Text("·  " + Flow.duration(record.duration))
                if let code = record.spokenLanguage { Text("·  " + Flow.languageName(code)) }
                if busy {
                    ProgressView().controlSize(.small)
                    Text("Working locally…")
                }
                Spacer()
                actions
            }.font(.flow(12, .medium)).foregroundStyle(Flow.muted)
            if versions.count > 1 {
                Picker("Version", selection: $selected) {
                    ForEach(versions, id: \.self) { option in
                        Text(option == .draft && record.outlineOnly == true ? "Outline" : option.rawValue).tag(option)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            }
            content
            if !feedback.isEmpty {
                Text(feedback).font(.flow(12)).foregroundStyle(Flow.orange)
            } else if let error = state.studio.failures[record.id] {
                Text(error).font(.flow(12)).foregroundStyle(Flow.orange).lineLimit(3)
            } else if selected == .draft && record.outlineOnly == true && !busy {
                Text("Local outline · Set up the assistant to generate a full draft.").font(.flow(12)).foregroundStyle(
                    Flow.muted)
            } else if selected == .english && record.english != nil {
                Label(
                    "Machine translation · Check names, numbers and meaning before sharing.",
                    systemImage: "character.bubble"
                ).font(.flow(12)).foregroundStyle(Flow.muted)
            }
            HStack(spacing: 12) {
                FlowIcon(record.isPinned ? "pin.slash" : "pin", record.isPinned ? "Unpin" : "Pin") {
                    store?.togglePin(record)
                }
                CopyButton(text: value).disabled(value.isEmpty)
                if let target = app.insertTarget, selected != .marks, selected != .check {
                    Button("Insert into \(target.localizedName ?? "app")", systemImage: "arrow.turn.down.left") {
                        app.reinsert(value, into: target)
                    }.lineLimit(1).disabled(value.isEmpty)
                }
                Spacer()
                if selected == .marks {
                    Button("Export brief & images", systemImage: "square.and.arrow.up") { export() }.buttonStyle(
                        FlowButton(primary: true))
                } else if selected == .text {
                    Button("Save changes") {
                        store?.updateText(record, to: draft.trimmed)
                        if store?.saveFailed == false { dismiss() }
                    }.keyboardShortcut(.return, modifiers: .command).buttonStyle(FlowButton(primary: true)).disabled(
                        draft.trimmed.isEmpty)
                } else if selected == .english && record.english == nil && !busy {
                    Button("Retry English") { generateTranslation() }.buttonStyle(FlowButton(primary: true))
                } else {
                    Button("Done") { dismiss() }.buttonStyle(FlowButton(primary: true))
                }
            }.font(.flow(13, .medium))
        }.frame(width: versions.count > 2 ? 608 : 520)
            .onAppear {
                draft = record.text
                if record.studioOutput != nil {
                    selected = .draft
                } else if versions.contains(.english) {
                    selected = .english
                }
            }.onChange(of: selected) { _, _ in feedback = "" }
    }
    @ViewBuilder private var content: some View {
        Group {
            if selected == .marks {
                let frames = record.frames
                if frames.indices.contains(selectedMark) {
                    let mark = frames[selectedMark]
                    VStack {
                        HStack {
                            ForEach(frames.indices, id: \.self) { i in
                                Button("\(i+1)") { selectedMark = i }.foregroundStyle(
                                    i == selectedMark ? Flow.orange : Flow.text
                                )
                                .padding(5)
                            }
                            Spacer()
                            Text(mark.timestamp + " · " + mark.app).font(.flow(12))
                        }
                        if let image = NSImage(data: mark.jpeg) { Image(nsImage: image).resizable().scaledToFit() }
                        Text(mark.surroundingText).font(.flow(13)).lineLimit(2).textSelection(.enabled)
                    }.padding(12)
                }
            } else if selected == .english, let english = record.english {
                HStack(spacing: 0) {
                    translationColumn(
                        Flow.languageName(record.spokenLanguage ?? "auto"), text: record.sourceText, accent: false)
                    Divider()
                    translationColumn("English", text: english, accent: true)
                }
            } else if selected == .check {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Check the work against each line. Marks stay on this Mac.").font(.flow(12))
                            .foregroundStyle(Flow.muted)
                        let steps = Self.checks(from: value)
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            let key = "\(index)/" + step
                            Toggle(
                                isOn: Binding(
                                    get: { record.checkedSteps?.contains(key) == true },
                                    set: { _ in store?.toggleStep(key, in: record) })
                            ) {
                                Text(step).fixedSize(horizontal: false, vertical: true)
                            }.toggleStyle(.checkbox)
                        }
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if selected == .text {
                TextEditor(text: $draft).scrollContentBackground(.hidden).lineSpacing(3).padding(10).accessibilityLabel(
                    "Dictation text")
            } else {
                ScrollView {
                    Text(
                        value.isEmpty
                            ? busy ? "Translating on your Mac…" : "No English version yet. Your original is saved."
                            : value
                    )
                    .lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                }
            }
        }.frame(height: selected == .marks ? 306 : versions.count > 2 ? 250 : 161)
            .background(.white, in: RoundedRectangle(cornerRadius: 10)).overlay(
                RoundedRectangle(cornerRadius: 10).stroke(Flow.line))
    }
    private func translationColumn(_ title: String, text: String, accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.flow(13, .semibold)).foregroundStyle(accent ? Flow.orange : Flow.text)
                Spacer()
                CopyButton(text: text)
            }
            ScrollView {
                Text(text).font(.flow(15)).lineSpacing(5).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(15).frame(maxWidth: .infinity).background(accent ? Flow.orange.opacity(0.035) : .clear)
    }

    private var actions: some View {
        Menu {
            Button(record.english == nil ? "Translate original to English" : "Re-translate original") {
                generateTranslation()
            }.disabled(busy)
            if let plan = record.plan, plan.purpose != .dictate {
                Button("Regenerate " + plan.title) { compose(plan) }.disabled(busy)
            }
            Menu("Create from original") {
                Button("Builder brief") {
                    compose(SessionPlan(purpose: .builder, translate: false, project: record.plan?.project))
                }
                Button("Meeting notes") {
                    compose(SessionPlan(purpose: .meeting, translate: false, project: record.plan?.project))
                }
                ForEach(state.studio.library.recipes) { recipe in
                    Button(recipe.name) {
                        compose(
                            SessionPlan(
                                purpose: .workflow, translate: false, project: record.plan?.project, recipe: recipe))
                    }
                }
            }.disabled(busy)
            Divider()
            Button("Remember in project…") {
                let studio = state.studio
                studio.newDetail = value.prefixString(6000)
                studio.newTopic = ""
                studio.newSource = record.id
                studio.tab = .memory
                app.open(.studio)
            }.disabled(value.isEmpty)
            Button("Assistant settings…") { app.settings(.assistant) }
        } label: {
            Label("Actions", systemImage: "sparkles")
        }.flowMenu(indicator: true)
    }
    private func generateTranslation() {
        guard state.studio.activeWriter else {
            app.settings(.assistant)
            return
        }
        let plan = record.plan ?? SessionPlan(purpose: .dictate, translate: true)
        Task {
            await app.generate(
                record, request: app.makeRequest(record: record, plan: plan), translate: true, compose: false)
            if record.english != nil { selected = .english }
        }
    }
    private func compose(_ plan: SessionPlan) {
        Task {
            await app.generate(
                record, request: app.makeRequest(record: record, plan: plan), translate: false, compose: true)
            if record.studioOutput != nil { selected = .draft }
        }
    }
    static func checks(from value: String) -> [String] {
        let lines = value.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        let start = lines.firstIndex {
            $0.lowercased().contains("acceptance check") || $0.lowercased().contains("acceptance criteria")
        }
        let choices = start.map { Array(lines.dropFirst($0 + 1).prefix(while: { !$0.hasPrefix("#") })) } ?? []
        return (choices.isEmpty ? lines : choices).map { $0.replacingOccurrences(of: "- [ ] ", with: "") }
    }
    private func export() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            try PointFrame.export(record.frames, brief: record.studioOutput ?? record.sourceText, to: folder)
            feedback = "Exported a local folder with the brief and \(record.frames.count) marked images."
        } catch { feedback = "Couldn’t export. Choose a writable folder." }
    }
}
