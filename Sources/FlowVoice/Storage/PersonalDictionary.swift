import Foundation

@MainActor
@Observable
final class PersonalDictionary {
    private(set) var entries: [String: String] = [:]

    private let fileURL: URL

    init(directory: URL? = nil) {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        let dir = directory ?? appSupport.appendingPathComponent("FlowVoice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("personal_dictionary.json")
        load()
    }

    /// Add or update a correction.
    /// `spoken` is what the STT produces, `corrected` is what the user wants.
    func addCorrection(spoken: String, corrected: String) {
        let key = spoken.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let value = corrected.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty && !value.isEmpty else { return }
        entries[key] = value
        save()
    }

    func removeCorrection(spoken: String) {
        entries.removeValue(forKey: spoken.lowercased())
        save()
    }

    func applyCorrections(to text: String) -> String {
        var result = text
        for (spoken, corrected) in entries {
            // Case-insensitive word boundary replacement
            let pattern = "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: spoken))(?![\\p{L}\\p{N}])"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: NSRegularExpression.escapedTemplate(for: corrected)
                )
            }
        }
        return result
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            entries = [:]
            return
        }
        entries = dict
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
