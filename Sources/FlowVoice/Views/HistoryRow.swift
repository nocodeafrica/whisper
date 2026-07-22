import SwiftUI

struct HistoryRow: View {
    let record: TranscriptionRecord
    let onReinsert: () -> Void
    let onCopy: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    let onEditCommit: (String) -> Void

    @State private var isEditing = false
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isEditing {
                TextField("Edit text", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...6)
                    .onSubmit { commit() }
                HStack {
                    Button("Save") { commit() }
                    Button("Cancel") { isEditing = false }
                }
                .font(.caption)
            } else {
                Text(record.text)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }

            HStack(spacing: 10) {
                Text(record.date, style: .date)
                Text(record.date, style: .time)
                if record.duration > 0 {
                    Text("\(Int(record.duration))s")
                }
                if let app = record.appName, !app.isEmpty {
                    Text(app)
                }
                if record.wasEnhanced {
                    Image(systemName: "sparkles")
                }
                if record.status == .failed {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Spacer()
                Button(action: onReinsert) { Image(systemName: "arrow.uturn.left") }
                    .help("Insert into current app")
                Button(action: onCopy) { Image(systemName: "doc.on.doc") }
                    .help("Copy")
                Button { draft = record.text; isEditing = true } label: { Image(systemName: "pencil") }
                    .help("Edit")
                Button(action: onPin) { Image(systemName: record.isPinned ? "pin.fill" : "pin") }
                    .help(record.isPinned ? "Unpin" : "Pin")
                Button(action: onDelete) { Image(systemName: "trash") }
                    .help("Delete")
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { onEditCommit(trimmed) }
        isEditing = false
    }
}
