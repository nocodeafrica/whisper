import SwiftUI

@main
struct FlowVoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Menu bar only app — no main window.
        // Settings are opened via the menu bar dropdown → AppDelegate.openSettings()
        // We use a minimal Settings scene to satisfy SwiftUI's requirement for at least one scene.
        Settings {
            EmptyView()
                .frame(width: 0, height: 0)
        }
    }
}
