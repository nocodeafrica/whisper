import SwiftUI
import Combine

enum RecordingState: Equatable {
    case idle
    case recording
    case transcribing
    case enhancing
    case inserting
}

enum ActivationMode: String, CaseIterable, Identifiable {
    case pushToTalk = "Push to Talk"
    case toggle = "Toggle"

    var id: String { rawValue }
}

enum DictationMode: Equatable {
    case dictation
    case command
}

enum WhisperModel: String, CaseIterable, Identifiable {
    case base = "base"
    case small = "small"
    case medium = "medium"
    case large = "large-v3-turbo"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .base: return "Base (142 MB)"
        case .small: return "Small (461 MB)"
        case .medium: return "Medium (1.5 GB)"
        case .large: return "Large (2.9 GB)"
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

@Observable
final class AppState {
    var recordingState: RecordingState = .idle
    var dictationMode: DictationMode = .dictation
    var activationMode: ActivationMode = .pushToTalk

    var currentTranscript: String = ""
    var enhancedText: String = ""
    var statusMessage: String = "Ready"

    var selectedModel: WhisperModel = .small
    var isModelLoaded: Bool = false
    var isModelDownloading: Bool = false
    var modelDownloadProgress: Double = 0.0

    var showSettings: Bool = false
    var showFloatingPanel: Bool = false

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

    func reset() {
        recordingState = .idle
        currentTranscript = ""
        enhancedText = ""
        statusMessage = "Ready"
        dictationMode = .dictation
    }
}
