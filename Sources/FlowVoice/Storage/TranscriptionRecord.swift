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
