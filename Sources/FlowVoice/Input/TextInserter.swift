import Cocoa

final class TextInserter {

    // Saved clipboard state for restore
    private struct SavedPasteboardItem {
        let typesAndData: [(NSPasteboard.PasteboardType, Data)]
    }

    /// Insert text into the currently focused application by using the clipboard and simulating Cmd+V.
    /// Saves and restores the previous clipboard contents.
    /// Call from the main thread.
    func insertText(_ text: String, into target: NSRunningApplication) {
        guard !text.isEmpty, target.isActive else { return }

        let pasteboard = NSPasteboard.general

        // Save all current clipboard contents (all types per item)
        let savedItems: [SavedPasteboardItem] = (pasteboard.pasteboardItems ?? []).map { item in
            SavedPasteboardItem(
                typesAndData: item.types.compactMap { type in
                    guard let data = item.data(forType: type) else { return nil }
                    return (type, data)
                }
            )
        }

        // Set our text on the clipboard
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let pasteRevision = pasteboard.changeCount

        // Schedule the paste on the next run loop iteration.
        // This avoids blocking the main thread while giving the pasteboard a moment.
        DispatchQueue.main.async { [self] in
            guard pasteboard.changeCount == pasteRevision else { return }
            if target.isActive { simulatePaste() }

            // Restore clipboard after the paste has time to complete
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard pasteboard.changeCount == pasteRevision else { return }
                pasteboard.clearContents()
                for savedItem in savedItems {
                    let newItem = NSPasteboardItem()
                    for (type, data) in savedItem.typesAndData {
                        newItem.setData(data, forType: type)
                    }
                    pasteboard.writeObjects([newItem])
                }
            }
        }
    }

    /// Get the currently selected text in the frontmost app (via Cmd+C).
    /// This performs a synchronous wait on a background queue — call from MainActor via a Task.
    func getSelectedText(completion: @escaping (String?) -> Void) {
        let pasteboard = NSPasteboard.general
        let savedChangeCount = pasteboard.changeCount

        // Simulate Cmd+C
        simulateCopy()

        // Wait briefly for the copy to propagate, then check on main thread
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            if pasteboard.changeCount > savedChangeCount {
                completion(pasteboard.string(forType: .string))
            } else {
                completion(nil)
            }
        }
    }

    /// Synchronous version for backward compatibility — uses a brief RunLoop spin instead of usleep.
    func getSelectedTextSync() -> String? {
        let pasteboard = NSPasteboard.general
        let savedChangeCount = pasteboard.changeCount

        simulateCopy()

        // Spin the run loop briefly to allow the copy event to propagate
        // This is friendlier than usleep because it processes events
        let deadline = Date().addingTimeInterval(0.15)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            if pasteboard.changeCount > savedChangeCount {
                return pasteboard.string(forType: .string)
            }
        }

        return nil
    }

    private func simulatePaste() {
        let source = CGEventSource(stateID: .hidSystemState)

        // V key = virtual keycode 0x09 (9)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func simulateCopy() {
        let source = CGEventSource(stateID: .hidSystemState)

        // C key = virtual keycode 0x08 (8)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
