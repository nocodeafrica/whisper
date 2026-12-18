import SwiftUI

struct EmptyRecords: View {
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: "waveform").font(.system(size: 28)).foregroundStyle(Flow.orange).padding(.bottom, 4)
            Text(title).font(.flow(15, .semibold))
            Text(message).font(.flow(13)).foregroundStyle(Flow.muted)
        }.frame(maxWidth: .infinity).padding(.vertical, 44)
    }
}

struct FilterField: View {
    let placeholder: String
    @Binding var query: String
    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Flow.muted)
            TextField(placeholder, text: $query)
            if !query.isEmpty { FlowIcon("xmark.circle.fill", "Clear search", size: 13) { query = "" } }
        }.flowField()
    }
}

struct HistoryFilter {
    var query = ""
    var source: String?
    var pinned = false

    func matches(_ rows: [TranscriptionRecord]) -> [TranscriptionRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.filter {
            (!pinned || $0.isPinned) && (source == nil || source == $0.source)
                && (trimmed.isEmpty || $0.source.localizedStandardContains(trimmed)
                    || $0.text.localizedStandardContains(trimmed))
        }.sorted { $0.date > $1.date }
    }
}

struct HistoryView: FlowSurface {
    let app: AppDelegate
    @State private var filter = HistoryFilter()
    @State private var clearing = false
    var body: some View {
        let rows = store?.fetchAll() ?? []
        let matches = filter.matches(rows)
        let groups = Dictionary(grouping: matches) { Calendar.current.startOfDay(for: $0.date) }
        VStack(spacing: 0) {
            FlowHeader(title: "History") {
                Picker("Filter", selection: $filter.pinned) {
                    Text("All").tag(false)
                    Text("Pinned").tag(true)
                }.pickerStyle(.segmented).frame(width: 150).labelsHidden().controlSize(.large)
            }
            RecordingDrafts(app: app)
            HStack {
                FilterField(placeholder: "Search dictations", query: $filter.query)
                Menu {
                    Button("All apps") { filter.source = nil }
                    Divider()
                    ForEach(Array(Set(rows.map(\.source))).sorted(), id: \.self) { source in
                        Button(source) { filter.source = source }
                    }
                } label: {
                    Label(filter.source ?? "All apps", systemImage: "line.3.horizontal.decrease")
                        .padding(.horizontal, 12).frame(height: 36).background(
                            .white, in: RoundedRectangle(cornerRadius: 9)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Flow.line))
                }.flowMenu()
                Menu {
                    Button("Clear history…", role: .destructive) { clearing = true }.disabled(rows.isEmpty)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 28, height: 30)
                }.flowMenu().accessibilityLabel("History options")
            }.padding(.bottom, 25)
            if matches.isEmpty {
                EmptyRecords(
                    title: rows.isEmpty ? "No dictations yet" : "No matching dictations",
                    message: rows.isEmpty ? "Start a recording to save it here." : "Try another word or filter.")
                if !rows.isEmpty { Button("Clear filters") { filter = HistoryFilter() }.buttonStyle(FlowButton()) }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                        let entries = groups[day] ?? []
                        Text(dayTitle(day)).font(.flow(13, .semibold)).foregroundStyle(Flow.muted).padding(.top, 8)
                        ForEach(entries) { record in
                            if record.id != entries.first?.id { Rectangle().fill(Flow.line).frame(height: 1) }
                            HistoryRow(app: app, record: record)
                        }
                    }
                }
            }
        }.alert("Clear all dictations?", isPresented: $clearing) {
            Button("Clear history", role: .destructive) {
                store?.clearAll()
                filter = HistoryFilter()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes all saved dictations, including pinned items.")
        }
    }
    private func dayTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .long, time: .omitted)
    }
}

struct SearchSheet: FlowSurface {
    let app: AppDelegate
    @State private var query = ""
    @FocusState private var focused: Bool
    var body: some View {
        let matches = HistoryFilter(query: query).matches(store?.fetchAll() ?? []).prefix(query.isEmpty ? 3 : 12)
        let words = app.personalDictionary.entries.filter {
            !query.isEmpty && ($0.key + " " + $0.value).localizedStandardContains(query)
        }.keys.sorted()
        let pages = FlowPage.allCases.filter { query.isEmpty || $0.rawValue.localizedStandardContains(query) }
        VStack(spacing: 12) {
            SheetTitle(title: "Search FlowVoice")
            FilterField(placeholder: "Search dictations, words and settings", query: $query).focused($focused)
                .onSubmit {
                    if let first = matches.first {
                        state.sheet = .record(first)
                    } else if let word = words.first {
                        state.sheet = .word(word)
                    } else if let page = pages.first {
                        app.open(page)
                    }
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if !matches.isEmpty { section("Dictations") }
                    ForEach(Array(matches)) { row in
                        Button {
                            state.sheet = .record(row)
                        } label: {
                            HStack {
                                AppBadge(name: row.appName, size: 26)
                                Text(row.text).lineLimit(1)
                                Spacer()
                            }.padding(7)
                        }.buttonStyle(FlatButton())
                    }
                    if !words.isEmpty { section("Dictionary") }
                    ForEach(words, id: \.self) { word in
                        Button {
                            state.sheet = .word(word)
                        } label: {
                            Label("\(word)  →  \(app.personalDictionary.entries[word] ?? "")", systemImage: "book")
                                .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(FlatButton())
                    }
                    if !pages.isEmpty { section("Go to") }
                    ForEach(pages) { page in
                        Button {
                            app.open(page)
                        } label: {
                            Label(page.rawValue, systemImage: page.icon).padding(9).frame(
                                maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(FlatButton())
                    }
                    if matches.isEmpty && words.isEmpty && pages.isEmpty {
                        EmptyRecords(title: "No results", message: "Try another word.")
                    }
                }
            }
        }.frame(width: 510, height: 485).onAppear { focused = true }
    }
    private func section(_ title: String) -> some View {
        Text(title).font(.flow(12, .semibold)).foregroundStyle(Flow.muted).padding(8)
    }
}
