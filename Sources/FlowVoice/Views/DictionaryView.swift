import SwiftUI

struct DictionaryView: FlowSurface {
    let app: AppDelegate
    @State private var query = ""
    @State private var removing: String?
    var body: some View {
        let entries = app.personalDictionary.entries
        let keys = entries.keys.filter {
            query.isEmpty || ($0 + " " + (entries[$0] ?? "")).localizedStandardContains(query)
        }.sorted()
        VStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "Dictionary") {
                Button("Add word", systemImage: "plus") { state.sheet = .word(nil) }.buttonStyle(
                    FlowButton(primary: true))
            }
            Text("Teach FlowVoice how to spell the names and phrases you use.").foregroundStyle(Flow.muted)
            HStack(spacing: 10) {
                FilterField(placeholder: "Search dictionary", query: $query)
                Button("Try a phrase", systemImage: "text.cursor") { state.sheet = .testPhrase }.buttonStyle(
                    FlowButton())
            }.padding(.vertical, 24)
            if keys.isEmpty {
                EmptyRecords(
                    title: query.isEmpty ? "No words yet" : "No matches", message: "Use Add word to save a correction.")
            } else {
                HStack {
                    Text("When you say").frame(maxWidth: .infinity, alignment: .leading)
                    Text("FlowVoice writes").frame(maxWidth: .infinity, alignment: .leading)
                }.font(.flow(12, .medium)).foregroundStyle(Flow.muted).padding(.trailing, 60).padding(.bottom, 12)
                ForEach(keys, id: \.self) { key in
                    Divider()
                    HStack {
                        Button {
                            state.sheet = .word(key)
                        } label: {
                            HStack {
                                HStack {
                                    Text(key)
                                    Spacer()
                                    Image(systemName: "arrow.right").padding(.trailing, 20)
                                }
                                .foregroundStyle(Flow.muted)
                                Text(entries[key] ?? "").font(.flow(14, .medium)).frame(
                                    maxWidth: .infinity, alignment: .leading)
                            }.padding(.vertical, 18).contentShape(Rectangle())
                        }
                        FlowIcon("pencil", "Edit correction") { state.sheet = .word(key) }
                        FlowIcon("trash", "Remove correction") { removing = key }
                    }
                }
            }
        }.alert(
            "Remove this correction?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { key in
            Button("Remove", role: .destructive) { app.personalDictionary.removeCorrection(spoken: key) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("FlowVoice will stop replacing “\($0)”.")
        }
    }
}

struct WordEditor: FlowSurface {
    let app: AppDelegate
    let key: String?
    @State private var spoken = ""
    @State private var corrected = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let normalized = spoken.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let duplicate = normalized != key && app.personalDictionary.entries[normalized] != nil
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(title: key == nil ? "Add word" : "Edit word")
            Text("When you say").font(.flow(13, .medium))
            TextField("flow voice", text: $spoken).flowField()
            Text("FlowVoice writes").font(.flow(13, .medium))
            TextField("FlowVoice", text: $corrected).flowField()
            if duplicate {
                Text("This phrase already has a correction. Edit that entry instead.").foregroundStyle(.red)
            }
            FlowNote(text: "Replacements apply to whole words and phrases, regardless of capitalization.", icon: "book")
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(FlowButton())
                Button(key == nil ? "Add word" : "Save changes") {
                    app.personalDictionary.addCorrection(spoken: normalized, corrected: corrected)
                    if let key, key != normalized { app.personalDictionary.removeCorrection(spoken: key) }
                    dismiss()
                }.keyboardShortcut(.defaultAction).buttonStyle(FlowButton(primary: true))
                    .disabled(
                        duplicate || normalized.isEmpty
                            || corrected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.frame(width: 405).onAppear {
            if let key {
                spoken = key
                corrected = app.personalDictionary.entries[key] ?? ""
            }
        }
    }
}

struct DictionaryTest: FlowSurface {
    let app: AppDelegate
    @State private var phrase = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(title: "Try a phrase")
            Text("You say").font(.flow(13, .medium))
            TextField("Type a sentence", text: $phrase, axis: .vertical).lineLimit(3...5).textFieldStyle(.plain)
                .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 10))
            Text("FlowVoice writes").font(.flow(13, .medium))
            ScrollView {
                Text(app.personalDictionary.applyCorrections(to: phrase)).frame(
                    maxWidth: .infinity, alignment: .leading
                )
                .textSelection(.enabled)
            }.padding(14).frame(height: 110).background(Flow.gray, in: RoundedRectangle(cornerRadius: 10))
        }.frame(width: 420).onAppear {
            if let word = app.personalDictionary.entries.keys.sorted().first { phrase = "I tried \(word) today." }
        }
    }
}

struct CommandExample {
    let name, detail, before, after, result: String
    var usesClaude = false

    static let all = [
        CommandExample(
            name: "New paragraph", detail: "Start a new paragraph.", before: "The first draft is ready.",
            after: "Send it to the team.", result: "The first draft is ready.\n\nSend it to the team."),
        CommandExample(
            name: "Scratch that", detail: "Remove the last thought and try again.", before: "Let’s meet at nine.",
            after: "Let’s meet at ten.", result: "Let’s meet at ten."),
        CommandExample(
            name: "Comma", detail: "Add punctuation as you speak.", before: "Good morning", after: "Maya.",
            result: "Good morning, Maya."),
        CommandExample(
            name: "Bullet point", detail: "Build a list while speaking.", before: "",
            after: "Book the room. Bullet point Send invites.", result: "• Book the room.\n• Send invites."),
        CommandExample(
            name: "Make it shorter", detail: "Turn a selection into a concise message.",
            before: "Just writing to let you know that the build is ready for you to take a look at.", after: "",
            result: "The build is ready for review.", usesClaude: true),
        CommandExample(
            name: "Make it professional", detail: "Adapt a casual note for email.",
            before: "Hey, can you send that doc over when you get a sec?", after: "",
            result: "Could you please send the document when you have a moment?", usesClaude: true),
    ]
}

struct VoiceCommands: FlowSurface {
    let app: AppDelegate
    var body: some View {
        let example = CommandExample.all[state.commandIndex]
        VStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "Voice commands") { SearchButton(app: app) }
            Text("Choose a phrase to see what happens when you say it.").foregroundStyle(Flow.muted)
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(CommandExample.all.indices, id: \.self) { index in
                        if index == 0 || index == 4 {
                            Text(index == 0 ? "During dictation" : "Edit selected text").heading(16).padding(
                                .vertical, 9)
                        }
                        let item = CommandExample.all[index]
                        let selected = state.commandIndex == index
                        Button {
                            state.commandIndex = index
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.name).font(.flow(14, .semibold))
                                    Text(item.detail).font(.flow(12.5)).foregroundStyle(Flow.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(
                                    selected ? Flow.orange : Flow.muted)
                            }.padding(13).background(
                                selected ? Flow.orange.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 12)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12).stroke(selected ? Flow.orange.opacity(0.24) : .clear)
                            )
                        }.buttonStyle(FlatButton())
                    }
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 15) {
                        Label(
                            example.usesClaude ? "Selected text" : "You say",
                            systemImage: example.usesClaude ? "wand.and.stars" : "mic"
                        )
                        .font(.flow(13)).foregroundStyle(.white.opacity(0.76))
                        if example.usesClaude {
                            Text(example.before)
                            Text("Hold \(state.holdKey.keyLabel) + C and say").font(.flow(13)).foregroundStyle(
                                .white.opacity(0.76))
                            Text(example.name).foregroundStyle(Color(hex: "#FF956B"))
                        } else {
                            Text(
                                "\(example.before) \(Text(example.name).foregroundStyle(Color(hex:"#FF956B"))) \(example.after)"
                            )
                        }
                        Rectangle().fill(.white.opacity(0.16)).frame(height: 1).padding(.vertical, 9)
                        Label("FlowVoice writes", systemImage: "text.cursor").font(.flow(13)).foregroundStyle(
                            .white.opacity(0.76))
                        Text(example.result)
                    }.lineSpacing(4).font(.flow(17)).foregroundStyle(.white).padding(27)
                        .frame(maxWidth: .infinity, minHeight: 290, alignment: .topLeading)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: "#3B2B23"), Flow.coal], startPoint: .topTrailing,
                                endPoint: .bottomLeading),
                            in: RoundedRectangle(cornerRadius: 17))
                    FlowNote(
                        text: example.usesClaude
                            ? "Voice edits send the selected text and command to Claude. Results can vary."
                            : "Formatting runs locally on your Mac.",
                        icon: example.usesClaude ? "cloud" : "laptopcomputer")
                    if example.usesClaude {
                        Button("Enhancement settings") { app.settings(.enhancement) }.buttonStyle(FlowButton())
                    }
                }.frame(maxWidth: .infinity).padding(.top, 7)
            }.padding(.top, 22)
        }
    }
}
