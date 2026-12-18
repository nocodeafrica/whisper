import Foundation

final class SettingsManager {
    static let shared = SettingsManager()

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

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
        static let hotkeyOption = "hotkeyOption"
        static let toggleHotkeyOption = "toggleHotkeyOption"
        static let waveformStyle = "workspaceWaveformStyle"
        static let waveformAccentHex = "workspaceWaveformAccentHex"
    }

    // The old recorder's preferences remain available both here and if a user rolls back.
    var previousLook: (style: WaveformStyle, hex: String)? {
        let raw = defaults.string(forKey: "waveformStyle")
        let hex = defaults.string(forKey: "waveformAccentHex")
        guard raw != nil || hex != nil else { return nil }
        return (raw.flatMap(WaveformStyle.init(rawValue:)) ?? .oscilloscope, hex ?? "#35E0C8")
    }

    var firstName: String {
        get {
            defaults.string(forKey: "firstName") ?? NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        }
        set { defaults.set(newValue, forKey: "firstName") }
    }

    var waveformStyle: WaveformStyle {
        get {
            guard let raw = defaults.string(forKey: Keys.waveformStyle),
                let style = WaveformStyle(rawValue: raw)
            else { return .silk }
            return style
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.waveformStyle) }
    }

    var waveformAccentHex: String {
        get { defaults.string(forKey: Keys.waveformAccentHex) ?? WaveformAccent.defaultHex }
        set { defaults.set(newValue, forKey: Keys.waveformAccentHex) }
    }

    var claudeAPIKey: String {
        get { defaults.string(forKey: Keys.claudeAPIKey) ?? "" }
        set { defaults.set(newValue, forKey: Keys.claudeAPIKey) }
    }

    var selectedModel: WhisperModel {
        get {
            guard let raw = defaults.string(forKey: Keys.selectedModel),
                let model = WhisperModel(rawValue: raw)
            else {
                return .small
            }
            return model
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.selectedModel) }
    }

    var enhancementEnabled: Bool {
        get { defaults.object(forKey: Keys.enhancementEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.enhancementEnabled) }
    }

    var contextAwareFormatting: Bool {
        get { defaults.object(forKey: Keys.contextAwareFormatting) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.contextAwareFormatting) }
    }

    var preserveConversation: Bool {
        get { defaults.object(forKey: "preserveConversation") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "preserveConversation") }
    }

    var language: String {
        get { defaults.string(forKey: Keys.language) ?? "en" }
        set { defaults.set(newValue, forKey: Keys.language) }
    }

    var floatingPanelPosition: CGPoint? {
        get {
            let x = defaults.double(forKey: Keys.floatingPanelX)
            let y = defaults.double(forKey: Keys.floatingPanelY)
            guard defaults.object(forKey: Keys.floatingPanelX) != nil,
                defaults.object(forKey: Keys.floatingPanelY) != nil
            else { return nil }
            return CGPoint(x: x, y: y)
        }
        set {
            defaults.set(newValue?.x, forKey: Keys.floatingPanelX)
            defaults.set(newValue?.y, forKey: Keys.floatingPanelY)
        }
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Keys.hasCompletedOnboarding) }
        set { defaults.set(newValue, forKey: Keys.hasCompletedOnboarding) }
    }

    var customHotkey: CustomHotkey {
        get {
            if let data = defaults.data(forKey: Keys.hotkeyOption),
                let hotkey = try? JSONDecoder().decode(CustomHotkey.self, from: data)
            {
                return hotkey
            }
            // Migrate from old string-based setting
            if let raw = defaults.string(forKey: Keys.hotkeyOption) {
                switch raw {
                case "fnGlobe": return .fnGlobe
                case "rightOption": return .rightOption
                case "leftControl": return .leftControl
                case "rightCommand": return .rightCommand
                default: break
                }
            }
            return .default
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.hotkeyOption)
            }
        }
    }

    var toggleHotkey: CustomHotkey {
        get {
            if let data = defaults.data(forKey: Keys.toggleHotkeyOption),
                let hotkey = try? JSONDecoder().decode(CustomHotkey.self, from: data)
            {
                return hotkey
            }
            return .leftControl
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.toggleHotkeyOption)
            }
        }
    }
}
