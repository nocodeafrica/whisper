import Cocoa

struct AppContext {
    let name: String
    let bundleID: String
    let category: AppCategory
}

final class ContextDetector {
    // Bundle ID to category mapping for common apps
    private static let knownApps: [String: AppCategory] = [
        // Email
        "com.apple.mail": .email,
        "com.google.Gmail": .email,
        "com.microsoft.Outlook": .email,
        "com.readdle.smartemail": .email,
        "com.superhuman.electron": .email,

        // Chat / messaging
        "com.tinyspeck.slackmacgap": .chat,
        "com.hnc.Discord": .chat,
        "com.facebook.archon.developerID": .chat, // Messenger
        "ru.keepcoder.Telegram": .chat,
        "net.whatsapp.WhatsApp": .chat,
        "com.apple.MobileSMS": .chat,
        "us.zoom.xos": .chat,
        "com.microsoft.teams2": .chat,

        // Code editors / IDEs
        "com.microsoft.VSCode": .code,
        "com.todesktop.230313mzl4w4u92": .code, // Cursor
        "dev.zed.Zed": .code,
        "com.sublimetext.4": .code,
        "com.apple.dt.Xcode": .code,
        "com.jetbrains.intellij": .code,
        "com.googlecode.iterm2": .terminal,
        "com.codeium.windsurf": .code,

        // Terminal
        "com.apple.Terminal": .terminal,
        "net.kovidgoyal.kitty": .terminal,
        "com.mitchellh.ghostty": .terminal,
        "co.zeit.hyper": .terminal,

        // Documents
        "com.microsoft.Word": .document,
        "com.google.Chrome": .browser, // Could be docs
        "com.apple.iWork.Pages": .document,
        "net.ia.iaWriter": .document,
        "com.ulyssesapp.mac": .document,
        "md.obsidian": .notes,
        "com.culturedcode.ThingsMac": .notes,
        "com.notion.id": .notes,

        // Notes
        "com.apple.Notes": .notes,
        "com.evernote.Evernote": .notes,

        // Browsers
        "com.apple.Safari": .browser,
        "org.mozilla.firefox": .browser,
        "com.brave.Browser": .browser,
        "company.thebrowser.Browser": .browser, // Arc
    ]

    func detectCurrentApp() -> AppContext {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return AppContext(name: "Unknown", bundleID: "", category: .other)
        }

        let name = frontApp.localizedName ?? "Unknown"
        let bundleID = frontApp.bundleIdentifier ?? ""
        let category = Self.knownApps[bundleID] ?? inferCategory(from: name, bundleID: bundleID)

        return AppContext(name: name, bundleID: bundleID, category: category)
    }

    private func inferCategory(from name: String, bundleID: String) -> AppCategory {
        let lowered = name.lowercased()
        let bundleLower = bundleID.lowercased()

        if lowered.contains("mail") || lowered.contains("email") {
            return .email
        }
        if lowered.contains("slack") || lowered.contains("discord") || lowered.contains("chat") ||
           lowered.contains("telegram") || lowered.contains("messages") {
            return .chat
        }
        if lowered.contains("code") || lowered.contains("studio") || lowered.contains("editor") ||
           lowered.contains("xcode") || lowered.contains("vim") || lowered.contains("cursor") ||
           bundleLower.contains("editor") || bundleLower.contains("ide") {
            return .code
        }
        if lowered.contains("terminal") || lowered.contains("iterm") || lowered.contains("console") {
            return .terminal
        }
        if lowered.contains("safari") || lowered.contains("chrome") || lowered.contains("firefox") ||
           lowered.contains("browser") {
            return .browser
        }
        if lowered.contains("note") || lowered.contains("notion") || lowered.contains("obsidian") {
            return .notes
        }
        if lowered.contains("word") || lowered.contains("pages") || lowered.contains("doc") ||
           lowered.contains("writer") {
            return .document
        }

        return .other
    }
}
