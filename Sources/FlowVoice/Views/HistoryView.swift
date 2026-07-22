import SwiftUI
import AppKit

struct HistoryView: View {
    let store: HistoryStore
    let onReinsert: (String) -> Void

    @State private var query = ""
    @State private var showPinnedOnly = false
    @State private var records: [TranscriptionRecord] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search history", text: $query)
                    .textFieldStyle(.plain)
                    .onChange(of: query) { _, _ in refresh() }
                Picker("", selection: $showPinnedOnly) {
                    Text("All").tag(false)
                    Text("Pinned").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: showPinnedOnly) { _, _ in refresh() }
            }
            .padding(10)
            Divider()

            if records.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(records) { record in
                        HistoryRow(
                            record: record,
                            onReinsert: { onReinsert(record.text) },
                            onCopy: { copy(record.text) },
                            onPin: { store.togglePin(record); refresh() },
                            onDelete: { store.delete(record); refresh() },
                            onEditCommit: { store.updateText(record, to: $0); refresh() }
                        )
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 460, minHeight: 420)
        .onAppear { refresh() }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: query.isEmpty ? "clock" : "magnifyingglass")
                .font(.largeTitle).foregroundStyle(.tertiary)
            Text(query.isEmpty ? "No dictations yet" : "No matches for \"\(query)\"")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func refresh() {
        var result = store.search(query)
        if showPinnedOnly { result = result.filter(\.isPinned) }
        records = result
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
