import SwiftUI

enum RecordingState: Equatable {
    case idle
    case recording
    case transcribing
    case enhancing
    case inserting
    case error
}

// MARK: - Transcription History

enum TranscriptionStatus: String, Codable {
    case success
    case failed
}

struct TranscriptionRecord: Identifiable, Codable {
    let id: UUID
    let text: String
    let date: Date
    let duration: TimeInterval
    let wasEnhanced: Bool
    var status: TranscriptionStatus

    init(text: String, duration: TimeInterval = 0, wasEnhanced: Bool = false, status: TranscriptionStatus = .success) {
        self.id = UUID()
        self.text = text
        self.date = Date()
        self.duration = duration
        self.wasEnhanced = wasEnhanced
        self.status = status
    }
}

struct CustomHotkey: Codable, Equatable {
    var keyCode: Int64
    var modifierFlags: UInt64
    var isModifierOnly: Bool
    var displayName: String

    // MARK: - Presets

    static let rightOption = CustomHotkey(
        keyCode: 61,
        modifierFlags: CGEventFlags.maskAlternate.rawValue,
        isModifierOnly: true,
        displayName: "Right ⌥ Option"
    )

    static let leftOption = CustomHotkey(
        keyCode: 58,
        modifierFlags: CGEventFlags.maskAlternate.rawValue,
        isModifierOnly: true,
        displayName: "Left ⌥ Option"
    )

    static let leftControl = CustomHotkey(
        keyCode: 59,
        modifierFlags: CGEventFlags.maskControl.rawValue,
        isModifierOnly: true,
        displayName: "Left ⌃ Control"
    )

    static let rightControl = CustomHotkey(
        keyCode: 62,
        modifierFlags: CGEventFlags.maskControl.rawValue,
        isModifierOnly: true,
        displayName: "Right ⌃ Control"
    )

    static let rightCommand = CustomHotkey(
        keyCode: 54,
        modifierFlags: CGEventFlags.maskCommand.rawValue,
        isModifierOnly: true,
        displayName: "Right ⌘ Command"
    )

    static let rightShift = CustomHotkey(
        keyCode: 60,
        modifierFlags: CGEventFlags.maskShift.rawValue,
        isModifierOnly: true,
        displayName: "Right ⇧ Shift"
    )

    static let fnGlobe = CustomHotkey(
        keyCode: 63,
        modifierFlags: CGEventFlags.maskSecondaryFn.rawValue,
        isModifierOnly: true,
        displayName: "Globe (Fn)"
    )

    static let `default` = fnGlobe

    static let presets: [CustomHotkey] = [
        .rightOption, .leftOption, .leftControl, .rightControl, .rightCommand, .rightShift
    ]

    // MARK: - Display

    var shortLabel: String { displayName }

    var commandModeLabel: String { "\(shortLabel) + C" }

    var setupNote: String? {
        if keyCode == 63 && isModifierOnly {
            return "Requires: System Settings → Keyboard → \"Press Globe key to\" → Do Nothing"
        }
        return nil
    }
}

enum DictationMode: Equatable {
    case dictation
    case command
}

enum WhisperModel: String, CaseIterable, Identifiable {
    case base = "base"
    case small = "small"
    case medium = "medium"
    case large = "large-v3"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .base: return "Base (142 MB)"
        case .small: return "Small (461 MB)"
        case .medium: return "Medium (1.5 GB)"
        case .large: return "Large v3 (2.9 GB)"
        }
    }

    var description: String {
        switch self {
        case .base: return "Fastest, good for quick notes"
        case .small: return "Best balance of speed and accuracy"
        case .medium: return "Higher accuracy, slight delay"
        case .large: return "Maximum accuracy, more RAM usage"
        }
    }
}

@MainActor
@Observable
final class AppState {
    var recordingState: RecordingState = .idle
    var dictationMode: DictationMode = .dictation

    var currentTranscript: String = ""
    var enhancedText: String = ""
    var statusMessage: String = "Ready"
    var errorMessage: String = ""

    var selectedModel: WhisperModel = .small
    var isModelLoaded: Bool = false
    var isModelDownloading: Bool = false
    var modelDownloadProgress: Double = 0.0

    var showSettings: Bool = false
    var showFloatingPanel: Bool = false
    var isDockExpanded: Bool = false
    var audioLevel: Float = 0.0

    // Transcription history (last 20)
    var transcriptionHistory: [TranscriptionRecord] = []
    var recordingStartTime: Date?

    private static let historyKey = "FlowVoice_TranscriptionHistory"
    private static let maxHistory = 20

    var isRecording: Bool {
        recordingState == .recording
    }

    var isProcessing: Bool {
        switch recordingState {
        case .transcribing, .enhancing, .inserting:
            return true
        default:
            return false
        }
    }

    var hasError: Bool {
        recordingState == .error
    }

    init() {
        loadHistory()
    }

    func addToHistory(_ text: String, wasEnhanced: Bool = false, status: TranscriptionStatus = .success) {
        let duration = recordingStartTime.map { Date().timeIntervalSince($0) } ?? 0
        let record = TranscriptionRecord(text: text, duration: duration, wasEnhanced: wasEnhanced, status: status)
        transcriptionHistory.insert(record, at: 0)
        if transcriptionHistory.count > Self.maxHistory {
            transcriptionHistory = Array(transcriptionHistory.prefix(Self.maxHistory))
        }
        saveHistory()
    }

    func clearHistory() {
        transcriptionHistory.removeAll()
        saveHistory()
    }

    func reset() {
        recordingState = .idle
        currentTranscript = ""
        enhancedText = ""
        statusMessage = "Ready"
        errorMessage = ""
        dictationMode = .dictation
        recordingStartTime = nil
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(transcriptionHistory) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    private func loadHistory() {
        if let data = UserDefaults.standard.data(forKey: Self.historyKey),
           let history = try? JSONDecoder().decode([TranscriptionRecord].self, from: data) {
            transcriptionHistory = history
        }
    }
}
