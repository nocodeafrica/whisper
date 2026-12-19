import Foundation

/// Each segment covers [previous.end, end) in the original recording.
/// A nil result is a recoverable gap. An empty result is confirmed silence.
struct TranscriptPart: Codable, Identifiable, Equatable {
    let end: Int
    var text: String?
    var continuous = false
    var id: Int { end }
}

/// These identifiers are persisted in the journal. Old identifiers are metadata only.
/// Never use a previous recording's model to choose the decoder for a new session.
enum RecordingModel: String, Codable {
    case fluidMini = "fluid-speech-mini"
    case base, small, medium
    case large = "large-v3"
}

struct TranscriptDraft: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    let language: String
    let model: RecordingModel
    var parts: [TranscriptPart] = []
    var plan: SessionPlan?

    var canResumeWithFluid: Bool { language == "en" || language == "auto" }
    var isConversation: Bool { cursor >= 60 * SpeechWindow.rate }
    var cursor: Int { parts.last?.end ?? 0 }
    var missing: Int { parts.lazy.filter { $0.text == nil }.count }
    // Some alignments echo words on either side of a forced cut. Keep the
    // original hypotheses on disk and reconcile only an exact multi-word seam.
    func phrase(at index: Int) -> String {
        guard let phrase = parts[index].text else { return "[Untranscribed section]" }
        guard index > 0, parts[index - 1].continuous, let previous = parts[index - 1].text,
            let end = previous.last, !".!?:;。！？".contains(end)
        else { return phrase }
        let old = previous.split(whereSeparator: \.isWhitespace).suffix(5).map { $0.lowercased() }
        let new = phrase.split(whereSeparator: \.isWhitespace).prefix(6)
        for count in stride(from: min(old.count, new.count - 1), through: 2, by: -1) {
            if old.suffix(count).elementsEqual(new.prefix(count).map { $0.lowercased() }) {
                return String(phrase[new[count].startIndex...])
            }
        }
        return phrase
    }

    var text: String {
        var result = ""
        var lastBreak = 0
        for (index, part) in parts.enumerated() {
            let phrase = self.phrase(at: index)
            guard !phrase.isEmpty else { continue }
            if !result.isEmpty {
                if part.end - lastBreak >= 45 * SpeechWindow.rate {
                    result += "\n\n"
                    lastBreak = part.end
                } else {
                    result += " "
                }
            }
            result += phrase
        }
        return result
    }
}

struct InterruptedRecording: Identifiable, Equatable {
    let draft: TranscriptDraft
    let samples: Int
    var id: UUID { draft.id }
    var duration: TimeInterval { Double(max(draft.cursor, samples)) / Double(SpeechWindow.rate) }
    var hasText: Bool { draft.parts.contains { $0.text?.isEmpty == false } }
}

/// The raw audio and the last complete transcript checkpoint have independent
/// lifetimes. Reopening never truncates a file, even after an interrupted write.
struct RecordingJournal {
    static let defaultRoot = URL.applicationSupportDirectory.appending(
        path: "FlowVoice/Recovery", directoryHint: .isDirectory)
    let root: URL

    init(root: URL = Self.defaultRoot) { self.root = root }

    func folder(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    func audio(_ id: UUID) -> URL { folder(id).appending(path: "audio.pcm") }
    private func manifest(_ id: UUID) -> URL { folder(id).appending(path: "transcript.json") }

    func begin(language: String, model: RecordingModel, plan: SessionPlan? = nil) throws -> (
        TranscriptDraft, RecordingAudio
    ) {
        let draft = TranscriptDraft(id: UUID(), date: Date(), language: language, model: model, plan: plan)
        let dir = folder(draft.id)
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            var privateFolder = dir
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try privateFolder.setResourceValues(values)
            try commit(draft)
            let path = audio(draft.id)
            guard
                FileManager.default.createFile(atPath: path.path, contents: nil, attributes: [.posixPermissions: 0o600])
            else {
                throw CocoaError(.fileWriteUnknown)
            }
            return (draft, try RecordingAudio(url: path))
        } catch {
            try? discard(draft.id)
            throw error
        }
    }

    func commit(_ draft: TranscriptDraft) throws {
        let url = manifest(draft.id)
        try JSONEncoder().encode(draft).write(to: url, options: .atomic)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.synchronize()
    }

    func discard(_ id: UUID) throws { try FileManager.default.removeItem(at: folder(id)) }

    func pending() throws -> [InterruptedRecording] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let children = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.creationDateKey, .isSymbolicLinkKey])
        var result: [InterruptedRecording] = []
        for dir in children {
            guard let id = UUID(uuidString: dir.lastPathComponent) else { continue }
            let values = try dir.resourceValues(forKeys: [.creationDateKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true else { continue }
            let count = (try? audio(id).resourceValues(forKeys: [.fileSizeKey]).fileSize).map { $0 / 2 } ?? 0
            var draft = TranscriptDraft(id: id, date: values.creationDate ?? Date(), language: "auto", model: .fluidMini)
            if let data = try? Data(contentsOf: manifest(id)),
                let stored = try? JSONDecoder().decode(TranscriptDraft.self, from: data),
                stored.id == id, Self.valid(stored)
            {
                draft = stored
            }
            // A torn metadata write can still be recovered from the retained PCM.
            if count > 0 || draft.cursor > 0 {
                result.append(InterruptedRecording(draft: draft, samples: count))
            }
        }
        return result.sorted { $0.draft.date > $1.draft.date }
    }

    private static func valid(_ draft: TranscriptDraft) -> Bool {
        var position = 0
        for part in draft.parts {
            guard part.end > position, part.end <= position + SpeechWindow.limit else { return false }
            position = part.end
        }
        return true
    }

    /// Export is an explicit user action for a recording the decoder could not finish.
    func export(_ recording: InterruptedRecording, to destination: URL) throws {
        let bytes = recording.samples * 2
        guard bytes > 0, bytes <= Int(UInt32.max) - 36 else { throw CocoaError(.fileReadTooLarge) }
        let input = try FileHandle(forReadingFrom: audio(recording.id))
        defer { try? input.close() }
        var header = Data()
        func integer<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) }
        }
        header.append(contentsOf: "RIFF".utf8)
        integer(UInt32(36 + bytes))
        header.append(contentsOf: "WAVEfmt ".utf8)
        integer(UInt32(16))
        integer(UInt16(1))
        integer(UInt16(1))
        integer(UInt32(SpeechWindow.rate))
        integer(UInt32(SpeechWindow.rate * 2))
        integer(UInt16(2))
        integer(UInt16(16))
        header.append(contentsOf: "data".utf8)
        integer(UInt32(bytes))
        let temp = destination.deletingLastPathComponent().appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        try header.write(to: temp, options: .withoutOverwriting)
        let writer = try FileHandle(forWritingTo: temp)
        defer { try? writer.close() }
        try writer.seekToEnd()
        var left = bytes
        while left > 0 {
            guard let data = try input.read(upToCount: min(1 << 20, left)), !data.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try writer.write(contentsOf: data)
            left -= data.count
        }
        try writer.synchronize()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: destination)
        }
    }
}
