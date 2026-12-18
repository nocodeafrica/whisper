import SwiftUI
import UniformTypeIdentifiers

struct StudioBar: FlowSurface {
    let app: AppDelegate
    var body: some View {
        @Bindable var studio = state.studio
        HStack(spacing: 14) {
            if let draft = state.liveDraft {
                let mode = draft.plan?.purpose ?? .dictate
                Label(draft.plan?.title ?? mode.rawValue, systemImage: mode.icon)
                if mode == .point { Text("⌘⇧P to mark · \(studio.points.count) saved").foregroundStyle(Flow.orange) }
                Spacer()
                Text(Flow.languageName(draft.language))
                if draft.plan?.translate == true { Label("English", systemImage: "arrow.right") }
            } else {
                Menu {
                    Picker("Mode", selection: $studio.purpose) {
                        ForEach(RecordingPurpose.allCases) { option in
                            Label(option.rawValue, systemImage: option.icon).tag(option)
                        }
                    }.pickerStyle(.inline)
                    Divider()
                    Button("Open Studio") { app.open(.studio) }
                } label: {
                    Label(studio.purpose.rawValue, systemImage: studio.purpose.icon)
                }.flowMenu(indicator: true)
                if studio.purpose == .workflow {
                    RecipePicker(app: app)
                } else if studio.library.memory {
                    ProjectPicker(app: app)
                }
                Spacer(minLength: 8)
                if studio.region.missing(state.language) {
                    Button("Install speech pack") { app.settings(.languages) }.foregroundStyle(Flow.orange)
                } else if studio.library.translate && !studio.activeWriter {
                    Button("Set up translation") { app.settings(.assistant) }.foregroundStyle(Flow.orange)
                }
                Toggle("English output", isOn: $studio.library.translate).toggleStyle(.switch).controlSize(.small)
                    .help("Translate after saving the original in History")
                FlowIcon("slider.horizontal.3", "Languages and translation") { app.settings(.languages) }
            }
        }.font(.flow(13, .medium)).foregroundStyle(Flow.text).frame(height: 37).padding(.top, 10).disabled(
            state.isProcessing)
    }
}

struct ProjectPicker: FlowSurface {
    let app: AppDelegate
    var body: some View {
        let studio = state.studio
        Menu {
            ForEach(studio.library.projects) { project in
                Button(project.name) { studio.library.selectedProject = project.id }
            }
        } label: {
            Label(studio.project.name, systemImage: "folder").lineLimit(1).truncationMode(.tail).frame(
                maxWidth: 155, alignment: .leading)
        }
        .flowMenu(indicator: true)
    }
}

struct RecipePicker: FlowSurface {
    let app: AppDelegate
    var body: some View {
        let studio = state.studio
        Menu {
            ForEach(studio.library.recipes) { item in Button(item.name) { studio.library.selectedRecipe = item.id } }
            Divider()
            Button("Manage workflows") {
                studio.tab = .workflows
                app.open(.studio)
            }
        } label: {
            Text(studio.recipe?.name ?? "Choose a workflow").lineLimit(1).frame(maxWidth: 145, alignment: .leading)
        }.flowMenu(indicator: true)
    }
}

struct StudioView: FlowSurface {
    let app: AppDelegate
    var body: some View {
        @Bindable var studio = state.studio
        VStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "Studio") {
                Picker("Studio", selection: $studio.tab) {
                    ForEach(StudioTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).controlSize(.large).frame(width: 325)
            }
            switch studio.tab {
            case .create: StudioCreate(app: app)
            case .memory: ProjectMemoryView(app: app)
            case .workflows: WorkflowsView(app: app)
            }
        }
    }
}

private struct StudioCreate: FlowSurface {
    let app: AppDelegate
    var body: some View {
        @Bindable var studio = state.studio
        let mode = studio.purpose
        VStack(alignment: .leading, spacing: 21) {
            HStack(alignment: .top, spacing: 17) {
                VStack(spacing: 6) {
                    ForEach(RecordingPurpose.allCases) { item in
                        let selected = mode == item
                        Button {
                            studio.purpose = item
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.icon).font(.system(size: 16)).frame(width: 20).foregroundStyle(
                                    selected ? Flow.orange : Flow.muted)
                                Text(item.rawValue).font(.flow(14, .medium)).lineLimit(1).minimumScaleFactor(0.88)
                                Spacer()
                                if selected {
                                    Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(
                                        Flow.orange)
                                }
                            }.padding(.horizontal, 14).frame(height: 49)
                                .background(
                                    selected ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 11)
                                )
                                .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? Flow.line : .clear))
                        }.buttonStyle(FlatButton()).disabled(state.recordingState != .idle)
                    }
                }.frame(width: 195)
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Image(systemName: mode.icon).font(.system(size: 26, weight: .medium)).foregroundStyle(
                            Color(hex: "#FF7952"))
                        Spacer()
                        FlowMark(size: 32).foregroundStyle(.white.opacity(0.6))
                    }
                    Text(mode.rawValue).heading(28)
                    Text(mode.hint).font(.flow(15)).foregroundStyle(.white.opacity(0.83)).fixedSize(
                        horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    HStack {
                        Button(state.isRecording ? "Follow recording" : "Start recording", systemImage: "mic.fill") {
                            app.open(.home)
                            if !state.isRecording { app.startDictation() }
                        }.buttonStyle(FlowButton(primary: true, record: true)).disabled(
                            !state.isRecording && !state.canRecord)
                        Spacer()
                        LanguagePicker(app: app)
                    }
                }.padding(24).frame(maxWidth: .infinity, minHeight: 269, alignment: .topLeading)
                    .foregroundStyle(.white).tint(.white)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: "#242123"), Color(hex: "#211D1B"), Color(hex: "#8F3C25")],
                            startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 19))
            }
            if mode == .meeting {
                TextField("One topic to check before you finish, e.g. delivery date", text: $studio.meetingGoal)
                    .flowField()
                FlowNote(
                    text:
                        "Use the selected microphone with everyone’s permission. Live suggestions link back to the words you spoke. Review the draft after you finish.",
                    icon: "person.2")
            } else if mode == .point {
                FlowNote(
                    text:
                        "Mark up to 12 areas. Each image includes a pointer trail, time and nearby words. The local assistant can describe the target. macOS will ask for screen recording permission on first use.",
                    icon: "scope")
            } else if mode == .workflow {
                HStack {
                    Text("Workflow").heading(16)
                    Spacer()
                    RecipePicker(app: app)
                }
            } else if mode == .builder {
                FlowNote(
                    text:
                        "Explain the change, what should stay the same and how to verify it. Your original words stay alongside the brief.",
                    icon: "checklist")
            }
            VStack(spacing: 0) {
                HStack {
                    Text("Project memory").heading(16)
                    Spacer()
                    if studio.library.memory { ProjectPicker(app: app) }
                    Toggle("Use project memory", isOn: $studio.library.memory).labelsHidden().toggleStyle(.switch)
                }.padding(.vertical, 15)
                Divider()
                PreferenceRow(
                    title: "Translate to English", detail: "Keep the original and English together in History."
                ) {
                    Toggle("Translate to English", isOn: $studio.library.translate).toggleStyle(.switch).labelsHidden()
                }
                Divider()
                PreferenceRow(
                    title: studio.activeWriter ? "Local assistant ready" : "Using editable outlines",
                    detail: studio.activeWriter
                        ? "Drafts and translations run on this Mac."
                        : "Set up the local assistant for translations and generated drafts."
                ) {
                    Button("Assistant", systemImage: "cpu") { app.settings(.assistant) }.buttonStyle(FlowButton())
                }
            }
        }
    }
}

struct MeetingPanel: FlowSurface {
    let app: AppDelegate
    @State private var selected: MeetingNotes.Category?
    var body: some View {
        let studio = state.studio
        let notes = studio.live
        let rows = notes.visible.filter { selected == nil || $0.kind == selected }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Live notes").heading(18)
                Spacer()
                if !notes.goal.trimmed.isEmpty {
                    Label(notes.goal, systemImage: notes.goalMentioned ? "checkmark.circle" : "bell")
                        .font(.flow(13, .medium)).foregroundStyle(notes.goalMentioned ? Flow.text : Flow.orange)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105))], spacing: 7) {
                ForEach(MeetingNotes.Category.allCases, id: \.self) { kind in
                    Button {
                        selected = selected == kind ? nil : kind
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: kind.icon).foregroundStyle(Flow.orange)
                                Spacer()
                                Text("\(notes.visible.filter{$0.kind == kind}.count)").heading(17)
                            }
                            Text(kind.rawValue).lineLimit(1).font(.flow(11.5, .medium)).minimumScaleFactor(0.78)
                        }.padding(10).background(
                            selected == kind ? Flow.orange.opacity(0.10) : .white,
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Flow.line))
                    }
                }
            }
            if rows.isEmpty {
                Text("Possible decisions, tasks and questions appear here as you talk.").font(.flow(13))
                    .foregroundStyle(Flow.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(rows.reversed()) { item in
                            HStack {
                                Text(item.timestamp).font(.system(size: 12, design: .monospaced)).foregroundStyle(
                                    Flow.muted)
                                Image(systemName: item.kind.icon).foregroundStyle(Flow.orange).frame(width: 24)
                                VStack(alignment: .leading) {
                                    Text(item.quote)
                                    if let prior = item.prior {
                                        Text("Earlier agreement · " + prior).font(.flow(12)).foregroundStyle(Flow.muted)
                                    }
                                }
                                Spacer()
                                FlowIcon("checkmark.circle", "Resolve suggestion") {
                                    studio.live.dismissed.insert(item.id)
                                }
                            }
                        }
                    }
                }.frame(maxHeight: 130)
            }
        }.padding(.top, 16)
    }
}
