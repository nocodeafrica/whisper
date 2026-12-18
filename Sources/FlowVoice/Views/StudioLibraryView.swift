import SwiftUI
import UniformTypeIdentifiers

struct ProjectMemoryView: FlowSurface {
    let app: AppDelegate
    @State private var projectName = ""
    @State private var adding = false
    @State private var query = ""
    @State private var answer = ""
    @State private var loading = false
    @State private var forget: ProjectFact?
    @State private var sources: [UUID] = []
    var body: some View {
        @Bindable var studio = state.studio
        let project = studio.project
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                ProjectPicker(app: app)
                Button("New project", systemImage: "plus") { adding.toggle() }.buttonStyle(FlowButton())
                Spacer()
                Toggle("Use memory", isOn: $studio.library.memory).toggleStyle(.switch)
            }
            if adding {
                HStack {
                    TextField("Project name", text: $projectName).flowField()
                    Button("Create") {
                        studio.addProject(projectName)
                        projectName = ""
                        adding = false
                    }.buttonStyle(FlowButton(primary: true)).disabled(projectName.trimmed.isEmpty)
                }
            }
            Text(
                "Only approved notes go into briefs. Ask a question to look up recordings made with memory on in this project."
            ).font(.flow(13)).foregroundStyle(Flow.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Ask about \(project.name)…", text: $query).flowField().onSubmit { ask() }
                Button(loading ? "Looking up…" : studio.activeWriter ? "Ask" : "Find recordings") { ask() }
                    .buttonStyle(FlowButton(primary: true)).disabled(
                        loading || query.trimmed.isEmpty || !studio.library.memory)
            }
            if !answer.isEmpty {
                Text(answer).textSelection(.enabled).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(sources.enumerated()), id: \.element) { i, id in
                if let row = try? store?.recording(id) {
                    Button {
                        app.edit(row)
                    } label: {
                        Text("[\(i+1)]  " + row.date.formatted() + "   " + row.sourceText.prefixString(100)).lineLimit(
                            1
                        ).font(.flow(13)).foregroundStyle(Flow.orange)
                    }
                }
            }
            Divider()
            Text("Remember a decision").heading(18)
            Text(
                "Use the same topic to replace an older decision. For example, save “Pricing” and “Keep FlowVoice free”."
            ).font(.flow(13)).foregroundStyle(Flow.muted)
            HStack {
                TextField("Topic", text: $studio.newTopic).frame(width: 135).flowField()
                TextField("Decision, preference or term", text: $studio.newDetail, axis: .vertical).lineLimit(1...3)
                    .flowField()
                Button("Remember") {
                    studio.remember()
                    clearAnswer()
                }.buttonStyle(FlowButton(primary: true))
                    .disabled(
                        studio.newDetail.trimmed.isEmpty || studio.newTopic.trimmed.isEmpty
                            || studio.newDetail.count > 6000 || studio.newTopic.count > 100)
            }
            if studio.newSource != nil {
                HStack {
                    Text("From a recording · Review the excerpt before saving.").font(.flow(12)).foregroundStyle(
                        Flow.muted)
                    Button("Clear") {
                        studio.newDetail = ""
                        studio.newSource = nil
                    }.foregroundStyle(Flow.orange)
                }
            }
            ForEach(project.current) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.topic).heading(15)
                        Text(item.detail).foregroundStyle(Flow.text).textSelection(.enabled).fixedSize(
                            horizontal: false, vertical: true)
                        if item.supersedes != nil {
                            DisclosureGroup("Earlier decisions") {
                                ForEach(
                                    project.facts.reversed().filter {
                                        $0.topic.localizedCaseInsensitiveCompare(item.topic) == .orderedSame
                                            && $0.id != item.id
                                    }
                                ) { previous in
                                    Text(previous.date.formatted() + " · " + previous.detail).frame(
                                        maxWidth: .infinity, alignment: .leading)
                                }
                            }.font(.flow(12)).foregroundStyle(Flow.muted)
                        }
                    }
                    Spacer()
                    FlowIcon("pencil", "Revise decision") {
                        studio.newTopic = item.topic
                        studio.newDetail = item.detail
                        studio.newSource = nil
                    }
                    FlowIcon("trash", "Forget topic") { forget = item }
                }
                Divider()
            }
        }.alert(item: $forget) { item in
            Alert(
                title: Text("Forget \(item.topic)?"),
                message: Text("All saved versions of this topic will be removed. Your transcripts are kept."),
                primaryButton: .destructive(Text("Forget")) {
                    studio.forget(topic: item.topic)
                    clearAnswer()
                }, secondaryButton: .cancel())
        }.onChange(of: project.id) { _, _ in
            clearAnswer()
            query = ""
            studio.newTopic = ""
            studio.newDetail = ""
            studio.newSource = nil
        }
        .onChange(of: studio.library.memory) { _, _ in clearAnswer() }
    }
    private func clearAnswer() {
        answer = ""
        sources = []
    }
    private func ask() {
        let studio = state.studio
        let question = query.trimmed
        let id = studio.project.id
        guard studio.library.memory, !loading, !question.isEmpty else { return }
        let records = app.memorySources(question)
        sources = records.map(\.id)
        answer = ""
        guard studio.activeWriter else {
            if sources.isEmpty { answer = "No matching recordings in this project." }
            return
        }
        loading = true
        Task {
            defer { loading = false }
            let output: String
            do { output = try await app.answer(question, sources: records) } catch {
                output = error.localizedDescription
            }
            if studio.library.memory, id == studio.project.id, question == query.trimmed { answer = output }
        }
    }
}

struct WorkflowsView: FlowSurface {
    let app: AppDelegate
    @State private var draft: Recipe?
    @State private var deleting = false
    @State private var imported = false
    var body: some View {
        let studio = state.studio
        let current = studio.recipe
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Voice workflows").heading(19)
                Spacer()
                Button("Import", systemImage: "square.and.arrow.down") { read() }.buttonStyle(FlowButton())
                Button("New workflow", systemImage: "plus") {
                    imported = false
                    draft = Recipe(name: "", instructions: "")
                }.buttonStyle(FlowButton(primary: true))
            }
            Text(
                "Start a short dictation with “Run workflow” and its name, or choose one before recording. Drafts stay in History until you copy or export them."
            ).font(.flow(14)).foregroundStyle(Flow.text).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(studio.library.recipes) { item in
                        Button {
                            studio.library.selectedRecipe = item.id
                            draft = nil
                            imported = false
                        } label: {
                            HStack {
                                Image(systemName: "doc.text").foregroundStyle(Flow.orange)
                                Text(item.name).lineLimit(2)
                                Spacer()
                            }.padding(11).background(
                                item.id == current?.id && draft == nil ? .white : Flow.side,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Flow.line))
                        }.buttonStyle(FlatButton())
                    }
                }.frame(width: 186)
                VStack(alignment: .leading, spacing: 14) {
                    if let binding = Binding($draft) {
                        if imported {
                            FlowNote(
                                text: "Review these instructions before saving the workflow.",
                                icon: "doc.text.magnifyingglass")
                        }
                        TextField("Workflow name", text: binding.name).flowField()
                        TextEditor(text: binding.instructions).scrollContentBackground(.hidden).padding(10).frame(
                            height: 170
                        )
                        .background(.white, in: RoundedRectangle(cornerRadius: 10)).overlay(
                            RoundedRectangle(cornerRadius: 10).stroke(Flow.line)
                        ).accessibilityLabel("Instructions")
                        HStack {
                            Button("Cancel") {
                                draft = nil
                                imported = false
                            }.buttonStyle(FlowButton())
                            Spacer()
                            let item = binding.wrappedValue
                            Button("Save workflow") {
                                studio.saveRecipe(
                                    Recipe(
                                        id: item.id, name: item.name.trimmed, instructions: item.instructions.trimmed))
                                draft = nil
                                imported = false
                            }.buttonStyle(FlowButton(primary: true)).disabled(
                                item.name.trimmed.isEmpty || item.instructions.trimmed.isEmpty || item.name.count > 70
                                    || item.instructions.count > 6000
                                    || studio.library.recipes.contains {
                                        $0.id != item.id
                                            && $0.name.localizedCaseInsensitiveCompare(item.name.trimmed)
                                                == .orderedSame
                                    })
                        }
                    } else if let current {
                        HStack {
                            Text(current.name).heading(18)
                            Spacer()
                            FlowIcon("pencil", "Edit") { draft = current }
                            FlowIcon("square.and.arrow.up", "Export instructions") { export(current) }
                            FlowIcon("trash", "Delete workflow") { deleting = true }
                        }
                        Text(current.instructions).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(Flow.text).textSelection(.enabled)
                        Divider()
                        Text("“Run workflow \(current.name)…”").foregroundStyle(Flow.orange)
                        Button("Use on Home", systemImage: "waveform") {
                            studio.purpose = .workflow
                            app.open(.home)
                        }.buttonStyle(FlowButton(primary: true))
                    } else {
                        Text("Create a workflow to get started.")
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(
                    Flow.side, in: RoundedRectangle(cornerRadius: 16))
            }
        }.alert("Delete this workflow?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                let id = current?.id
                studio.library.recipes.removeAll { $0.id == id }
                studio.library.selectedRecipe = nil
                if studio.recipe == nil { studio.purpose = .dictate }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
    private func read() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max) <= 32768 else {
                throw StudioError.invalidShare
            }
            draft = try Recipe.imported(Data(contentsOf: url))
            imported = true
        } catch { app.notify(StudioError.invalidShare.localizedDescription) }
    }
    private func export(_ recipe: Recipe) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "FlowVoice workflow.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try JSONEncoder().encode(recipe).write(to: url, options: .atomic) } catch {
            app.notify("Couldn’t export the workflow.")
        }
    }
}
