import Foundation
import SwiftData

enum TranscriptionStatus: String, Codable {
    case success
    case failed
}

@Model
final class TranscriptionRecord {
    var id: UUID
    var text: String
    var date: Date
    var duration: TimeInterval
    var wasEnhanced: Bool
    var statusRaw: String
    var isPinned: Bool
    var appName: String?
    // Optional columns keep the on-disk 3.1 history eligible for lightweight migration.
    var original: String?
    var spokenLanguage: String?
    var english: String?
    var pendingEnglish: Data?
    var studioOutput: String?
    var outlineOnly: Bool?
    var checkedSteps: [String]?
    var studioPlan: Data?
    @Attribute(.externalStorage) var visualNotes: Data?

    var plan: SessionPlan? { studioPlan.flatMap { try? JSONDecoder().decode(SessionPlan.self, from: $0) } }
    var frames: [PointFrame] {
        visualNotes.flatMap { try? JSONDecoder().decode([PointFrame].self, from: $0) } ?? []
    }
    var sourceText: String { original ?? text }
    var preferredText: String { english ?? text }
    func matches(_ query: String) -> Bool {
        [text, original, english, studioOutput, spokenLanguage, plan?.title].compactMap { $0 }.contains {
            $0.localizedStandardContains(query)
        }
    }

    init(
        text: String,
        date: Date = Date(),
        duration: TimeInterval = 0,
        wasEnhanced: Bool = false,
        status: TranscriptionStatus = .success,
        isPinned: Bool = false,
        appName: String? = nil
    ) {
        self.id = UUID()
        self.text = text
        self.date = date
        self.duration = duration
        self.wasEnhanced = wasEnhanced
        self.statusRaw = status.rawValue
        self.isPinned = isPinned
        self.appName = appName
    }

    var status: TranscriptionStatus {
        get { TranscriptionStatus(rawValue: statusRaw) ?? .success }
        set { statusRaw = newValue.rawValue }
    }
}
