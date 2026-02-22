import Cocoa

final class TextInserter {
    /// Insert text into the currently focused application by using the clipboard and simulating Cmd+V.
    /// Saves and restores the previous clipboard contents.
    func insertText(_ text: String) {
        guard !text.isEmpty else { return }

        let pasteboard = NSPasteboard.general

        // Save current clipboard contents
        let savedChangeCount = pasteboard.changeCount
        let savedItems = pasteboard.pasteboardItems?.compactMap { item -> (NSPasteboard.PasteboardType, Data)? in
            guard let types = item.types as? [NSPasteboard.PasteboardType] ?? nil else { return nil }
            for type in types {
                if let data = item.data(forType: type) {
                    return (type, data)
                }
            }
            return nil
        }

        // Set our text
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        // Small delay to ensure pasteboard is ready
        usleep(50_000) // 50ms

        // Simulate Cmd+V
        simulatePaste()

        // Restore clipboard after a short delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // Only restore if nothing else has changed the clipboard
            if pasteboard.changeCount == savedChangeCount + 1 {
                pasteboard.clearContents()
                if let items = savedItems {
                    for (type, data) in items {
                        pasteboard.setData(data, forType: type)
                    }
                }
            }
        }
    }

    /// Get the currently selected text in the frontmost app (via Cmd+C)
    func getSelectedText() -> String? {
        let pasteboard = NSPasteboard.general
        let savedChangeCount = pasteboard.changeCount

        // Simulate Cmd+C
        simulateCopy()

        // Wait a moment for the copy to complete
        usleep(100_000) // 100ms

        // Check if clipboard changed
        if pasteboard.changeCount > savedChangeCount {
            return pasteboard.string(forType: .string)
        }

        return nil
    }

    private func simulatePaste() {
        let source = CGEventSource(stateID: .hidSystemState)

        // V key = keycode 9
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func simulateCopy() {
        let source = CGEventSource(stateID: .hidSystemState)

        // C key = keycode 8
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
