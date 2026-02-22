import Foundation

final class SettingsManager {
    static let shared = SettingsManager()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let claudeAPIKey = "claudeAPIKey"
        static let selectedModel = "selectedModel"
        static let activationMode = "activationMode"
        static let enhancementEnabled = "enhancementEnabled"
        static let contextAwareFormatting = "contextAwareFormatting"
        static let language = "language"
        static let floatingPanelX = "floatingPanelX"
        static let floatingPanelY = "floatingPanelY"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let pushToTalkKeyCode = "pushToTalkKeyCode"
        static let pushToTalkModifiers = "pushToTalkModifiers"
    }

    var claudeAPIKey: String {
        get { defaults.string(forKey: Keys.claudeAPIKey) ?? "" }
        set { defaults.set(newValue, forKey: Keys.claudeAPIKey) }
    }

    var selectedModel: WhisperModel {
        get {
            guard let raw = defaults.string(forKey: Keys.selectedModel),
                  let model = WhisperModel(rawValue: raw) else {
                return .small
            }
            return model
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.selectedModel) }
    }

    var activationMode: ActivationMode {
        get {
            guard let raw = defaults.string(forKey: Keys.activationMode),
                  let mode = ActivationMode(rawValue: raw) else {
                return .pushToTalk
            }
            return mode
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.activationMode) }
    }

    var enhancementEnabled: Bool {
        get { defaults.object(forKey: Keys.enhancementEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.enhancementEnabled) }
    }

    var contextAwareFormatting: Bool {
        get { defaults.object(forKey: Keys.contextAwareFormatting) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.contextAwareFormatting) }
    }

    var language: String {
        get { defaults.string(forKey: Keys.language) ?? "en" }
        set { defaults.set(newValue, forKey: Keys.language) }
    }

    var floatingPanelPosition: CGPoint {
        get {
            let x = defaults.double(forKey: Keys.floatingPanelX)
            let y = defaults.double(forKey: Keys.floatingPanelY)
            if x == 0 && y == 0 { return CGPoint(x: 100, y: 100) }
            return CGPoint(x: x, y: y)
        }
        set {
            defaults.set(newValue.x, forKey: Keys.floatingPanelX)
            defaults.set(newValue.y, forKey: Keys.floatingPanelY)
        }
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Keys.hasCompletedOnboarding) }
        set { defaults.set(newValue, forKey: Keys.hasCompletedOnboarding) }
    }
}
