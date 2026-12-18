import SwiftUI

@main
struct FlowVoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var app

    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { app.open(.settings) }.keyboardShortcut(",")
                }
                CommandGroup(replacing: .newItem) {
                    Button("Show FlowVoice") { app.open(.home) }.keyboardShortcut("1")
                    Button("History") { app.open(.history) }.keyboardShortcut("2")
                    Button("Dictionary") { app.open(.dictionary) }.keyboardShortcut("3")
                    Button("Studio") { app.open(.studio) }.keyboardShortcut("4")
                    Button("Search FlowVoice…") { app.search() }.keyboardShortcut("k")
                }
                CommandMenu("Dictation") {
                    Button("Start or finish dictation") {
                        if app.appState.isRecording { app.finishRecording() } else { app.startDictation() }
                    }
                    Button(app.appState.protectDraft ? "Keep draft" : "Cancel recording") { app.cancelRecording() }
                    Divider()
                    Button("Voice commands") { app.open(.commands) }
                    Button("Appearance") { app.open(.appearance) }
                    Button("Shortcuts") { app.open(.shortcuts) }
                }
            }
    }
}
