import SwiftUI

@main
struct FlowVoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Menu bar app — no main window.
        // The Settings scene provides a standard settings window entry point.
        Settings {
            SettingsView(
                modelManager: appDelegate.modelManager,
                onModelChange: { [weak appDelegate] model in
                    appDelegate?.changeModel(to: model)
                },
                personalDictionary: appDelegate.personalDictionary
            )
        }
    }
}
