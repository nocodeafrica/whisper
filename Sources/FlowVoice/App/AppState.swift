import SwiftUI

enum RecordingState: Equatable {
    case idle
    case recording
    case transcribing
    case enhancing
    case inserting
    case error
}

// TranscriptionStatus and TranscriptionRecord now live in
// Storage/TranscriptionRecord.swift (SwiftData model).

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
        .rightOption, .leftOption, .leftControl, .rightControl, .rightCommand, .rightShift,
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

enum WhisperModel: String, Codable, CaseIterable, Identifiable {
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

    var liveDraft: TranscriptDraft?
    var recoverable: [InterruptedRecording] = []
    var capturedSamples = 0
    var isRecovering = false
    var preserveConversation: Bool {
        didSet { settings.preserveConversation = preserveConversation }
    }
    var protectDraft: Bool {
        liveDraft != nil
            && (capturedSamples >= 10 * SpeechWindow.rate || (recordingStartTime?.timeIntervalSinceNow ?? 0) <= -10)
    }
    var currentTranscript: String = ""
    var enhancedText: String = ""
    var statusMessage: String = "Ready"
    var errorMessage: String = ""

    var selectedModel: WhisperModel = .small
    var isModelLoaded: Bool = false
    var isModelDownloading: Bool = false
    var modelDownloadProgress: Double = 0.0

    var page: FlowPage = .home
    var settingsTab: SettingsTab = .general
    var commandIndex = 1
    var sheet: FlowSheet?
    var notice: String?
    var language: String {
        didSet { settings.language = language }
    }
    let studio: Studio
    var holdKey = SettingsManager.shared.customHotkey
    var tapKey = SettingsManager.shared.toggleHotkey
    var showDock = UserDefaults.standard.object(forKey: "showDock") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showDock, forKey: "showDock") }
    }
    var microphones: [Microphone] = []
    var microphoneUID = UserDefaults.standard.string(forKey: "microphoneUID") ?? "" {
        didSet { UserDefaults.standard.set(microphoneUID, forKey: "microphoneUID") }
    }
    var microphoneName: String {
        microphones.first(where: { $0.id == microphoneUID || (microphoneUID.isEmpty && $0.isDefault) })?.name
            ?? "System default"
    }
    var canRecord: Bool {
        (isModelLoaded || SpeechPack.pack(language) != nil) && recordingState == .idle && !isModelDownloading
    }
    var modelError: String?
    private let settings: SettingsManager
    var displayName: String {
        didSet { settings.firstName = displayName }
    }
    var previousApplication: NSRunningApplication?
    var homeVisible = false
    var isShortcutCapture = false
    var isDockExpanded: Bool = false
    var dockOpensBelow = false
    var recorderCenter: CGPoint? {
        get { settings.floatingPanelPosition }
        set { settings.floatingPanelPosition = newValue }
    }
    var audioLevel: Float = 0.0

    // Persistent history (SwiftData-backed via HistoryStore)
    var historyStore: HistoryStore?
    var recordingStartTime: Date?

    // Waveform appearance (persisted via SettingsManager, mirrored here so views react)
    var previousLook: (style: WaveformStyle, hex: String)? { settings.previousLook }
    var waveformStyle: WaveformStyle {
        didSet { settings.waveformStyle = waveformStyle }
    }
    var waveformAccentHex: String {
        didSet { settings.waveformAccentHex = waveformAccentHex }
    }
    var waveformAccent: Color { Color(hex: waveformAccentHex) }

    var recentHistory: [TranscriptionRecord] {
        historyStore?.fetchRecent(limit: 5) ?? []
    }

    var historyCount: Int {
        historyStore?.totalCount() ?? 0
    }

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

    init(settings: SettingsManager = .shared) {
        self.settings = settings
        language = settings.language
        studio = Studio(defaults: settings.defaults)
        preserveConversation = settings.preserveConversation
        displayName = settings.firstName
        waveformStyle = settings.waveformStyle
        waveformAccentHex = settings.waveformAccentHex
    }

    func attachStore(_ store: HistoryStore) {
        historyStore = store
    }

    func addToHistory(
        _ text: String, wasEnhanced: Bool = false, status: TranscriptionStatus = .success, appName: String? = nil
    ) {
        let duration = recordingStartTime.map { Date().timeIntervalSince($0) } ?? 0
        historyStore?.add(text: text, duration: duration, wasEnhanced: wasEnhanced, status: status, appName: appName)
    }

    func clearHistory() {
        historyStore?.clearAll()
    }

    func reset() {
        audioLevel = 0
        recordingState = .idle
        liveDraft = nil
        capturedSamples = 0
        isRecovering = false
        currentTranscript = ""
        enhancedText = ""
        statusMessage = "Ready"
        errorMessage = ""
        dictationMode = .dictation
        recordingStartTime = nil
    }

}
