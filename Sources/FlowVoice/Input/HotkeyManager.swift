import Cocoa
import os.log

final class HotkeyManager {
    // Callbacks (called on the main thread)
    var canMark = false
    var onMark: (() -> Void)?
    var onCancel: (() -> Void)?

    func syncRecording(_ active: Bool, command: Bool = false) {
        isRecording = active && !command
        isCommandMode = active && command
    }

    var onRecordingStart: (() -> Void)?
    var onRecordingStop: (() -> Void)?
    var onCommandModeStart: (() -> Void)?
    var onCommandModeStop: (() -> Void)?

    fileprivate(set) var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // Two configurable hotkeys
    private var pttHotkey: CustomHotkey = .default
    private var toggleHotkey: CustomHotkey = .leftControl

    // State
    private var isPttDown = false
    private var isToggleDown = false
    private var togglePressTime: Date?
    private var isRecording = false
    private var isCommandMode = false
    var commandIsHeld: Bool { isCommandMode && isPttDown }

    /// When true, the event tap ignores all events (used during shortcut recording)
    var isCapturing = false

    // Static reference so the C function pointer callback can reach this instance
    fileprivate static var shared: HotkeyManager?

    func setPTTHotkey(_ newHotkey: CustomHotkey) {
        if isRecording { stopRecording() }
        if isCommandMode { stopCommandMode() }
        pttHotkey = newHotkey
        isPttDown = false
    }

    func setToggleHotkey(_ newHotkey: CustomHotkey) {
        if isRecording { stopRecording() }
        toggleHotkey = newHotkey
        isToggleDown = false
        togglePressTime = nil
    }

    func pause() {
        isCapturing = true
    }

    func resume() {
        isCapturing = false
    }

    private var retryTimer: Timer?

    func start() {
        HotkeyManager.shared = self
        NSLog("[FlowVoice] HotkeyManager starting - PTT: %@ (keyCode=%lld), Toggle: %@ (keyCode=%lld)",
              pttHotkey.displayName, pttHotkey.keyCode, toggleHotkey.displayName, toggleHotkey.keyCode)

        // Request accessibility permission (this triggers the macOS prompt if not granted)
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        )
        FlowLog.log("Accessibility trusted: \(trusted)")

        createEventTap()

        // Periodically check if event tap is still alive and recreate if needed
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.ensureEventTapAlive()
        }
    }

    private func createEventTap() {
        // Clean up old tap if any
        if let oldTap = eventTap {
            CGEvent.tapEnable(tap: oldTap, enable: false)
        }
        if let oldSource = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), oldSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        let eventMask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: hotkeyCallback,
            userInfo: nil
        ) else {
            FlowLog.log("FAILED to create event tap - need Accessibility permission")
            return
        }

        eventTap = tap

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        FlowLog.log("Event tap created and enabled successfully")
    }

    private func ensureEventTapAlive() {
        if let tap = eventTap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                FlowLog.log("Event tap was disabled, re-enabling...")
                CGEvent.tapEnable(tap: tap, enable: true)
                // If re-enable fails, recreate
                if !CGEvent.tapIsEnabled(tap: tap) {
                    FlowLog.log("Re-enable failed, recreating event tap...")
                    createEventTap()
                }
            }
        } else {
            FlowLog.log("No event tap exists, attempting to create...")
            createEventTap()
        }
    }

    func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        HotkeyManager.shared = nil
    }

    fileprivate func handleEvent(_ event: CGEvent) -> Bool {
        if isCapturing { return false }

        let type = event.type
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        if isToggleDown && (type == .keyDown || (type == .flagsChanged && keyCode != toggleHotkey.keyCode)) {
            togglePressTime = nil
        }
        if type == .keyDown && keyCode == 53 && (isRecording || isCommandMode) {
            syncRecording(false)
            DispatchQueue.main.async { [weak self] in self?.onCancel?() }
            return true
        }
        // Our simulated Cmd+C must reach the editor without retriggering command mode.
        if type == .keyDown && keyCode == 8 && event.flags.contains(.maskCommand) && isCommandMode {
            return false
        }

        if canMark && isRecording && type == .keyDown && keyCode == 35
            && event.flags.contains([.maskCommand, .maskShift]) {
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                DispatchQueue.main.async { [weak self] in self?.onMark?() }
            }
            return true
        }

        // Check PTT hotkey
        if let consumed = handlePTT(event: event, type: type, keyCode: keyCode) {
            return consumed
        }

        // Check toggle hotkey
        if let consumed = handleToggle(event: event, type: type, keyCode: keyCode) {
            return consumed
        }

        // Command mode: PTT hotkey held + C key
        if type == .keyDown && isPttDown && keyCode == 8 {
            // Switch modes without transcribing the brief lead-in to the chord.
            isRecording = false
            if !isCommandMode { startCommandMode() }
            return true
        }

        return false
    }

    // MARK: - Push-to-Talk Hotkey

    /// Returns nil if event doesn't match PTT hotkey, otherwise Bool for consumed
    private func handlePTT(event: CGEvent, type: CGEventType, keyCode: Int64) -> Bool? {
        if pttHotkey.isModifierOnly {
            guard type == .flagsChanged && keyCode == pttHotkey.keyCode else { return nil }

            let hotkeyFlag = CGEventFlags(rawValue: pttHotkey.modifierFlags)
            let hotkeyDown = event.flags.contains(hotkeyFlag)

            if hotkeyDown && !isPttDown {
                isPttDown = true
                if !isCommandMode && !isRecording {
                    startRecording()
                }
            } else if !hotkeyDown && isPttDown {
                isPttDown = false
                if isCommandMode {
                    stopCommandMode()
                } else if isRecording {
                    stopRecording()
                }
            }
            return false // Don't consume flagsChanged events
        } else {
            // Key combo PTT
            if type == .keyDown {
                let requiredModifiers = CGEventFlags(rawValue: pttHotkey.modifierFlags)
                if keyCode == pttHotkey.keyCode &&
                   (requiredModifiers.rawValue == 0 || event.flags.contains(requiredModifiers)) {
                    if !isPttDown {
                        isPttDown = true
                        if !isCommandMode && !isRecording {
                            startRecording()
                        }
                    }
                    return true
                }
                return nil
            }
            if type == .keyUp && keyCode == pttHotkey.keyCode && isPttDown {
                isPttDown = false
                if isCommandMode {
                    stopCommandMode()
                } else if isRecording {
                    stopRecording()
                }
                return true
            }
            // Modifier released while holding key combo
            if type == .flagsChanged && isPttDown && pttHotkey.modifierFlags != 0 {
                let requiredModifiers = CGEventFlags(rawValue: pttHotkey.modifierFlags)
                if !event.flags.contains(requiredModifiers) {
                    isPttDown = false
                    if isCommandMode {
                        stopCommandMode()
                    } else if isRecording {
                        stopRecording()
                    }
                }
            }
            return nil
        }
    }

    // MARK: - Toggle Hotkey

    /// Returns nil if event doesn't match toggle hotkey, otherwise Bool for consumed
    private func handleToggle(event: CGEvent, type: CGEventType, keyCode: Int64) -> Bool? {
        if toggleHotkey.isModifierOnly {
            guard type == .flagsChanged && keyCode == toggleHotkey.keyCode else { return nil }

            let hotkeyFlag = CGEventFlags(rawValue: toggleHotkey.modifierFlags)
            let hotkeyDown = event.flags.contains(hotkeyFlag)

            if hotkeyDown && !isToggleDown {
                isToggleDown = true
                togglePressTime = Date()
            } else if !hotkeyDown && isToggleDown {
                isToggleDown = false
                // Only toggle on quick tap (< 0.4s) to avoid accidental triggers
                if let pressTime = togglePressTime,
                   Date().timeIntervalSince(pressTime) < 0.4 {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                }
                togglePressTime = nil
            }
            return false
        } else {
            // Key combo toggle
            if type == .keyDown {
                let requiredModifiers = CGEventFlags(rawValue: toggleHotkey.modifierFlags)
                if keyCode == toggleHotkey.keyCode &&
                   (requiredModifiers.rawValue == 0 || event.flags.contains(requiredModifiers)) {
                    if !isToggleDown {
                        isToggleDown = true
                        if isRecording {
                            stopRecording()
                        } else {
                            startRecording()
                        }
                    }
                    return true
                }
                return nil
            }
            if type == .keyUp && keyCode == toggleHotkey.keyCode && isToggleDown {
                isToggleDown = false
                return true
            }
            // Modifier released while holding key combo
            if type == .flagsChanged && isToggleDown && toggleHotkey.modifierFlags != 0 {
                let requiredModifiers = CGEventFlags(rawValue: toggleHotkey.modifierFlags)
                if !event.flags.contains(requiredModifiers) {
                    isToggleDown = false
                }
            }
            return nil
        }
    }

    // MARK: - Actions

    private func startRecording() {
        guard !isRecording && !isCommandMode else { return }
        isRecording = true
        FlowLog.log("HotkeyManager: startRecording triggered")
        DispatchQueue.main.async { [weak self] in
            self?.onRecordingStart?()
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        FlowLog.log("HotkeyManager: stopRecording triggered")
        DispatchQueue.main.async { [weak self] in
            self?.onRecordingStop?()
        }
    }

    private func startCommandMode() {
        isCommandMode = true
        DispatchQueue.main.async { [weak self] in
            self?.onCommandModeStart?()
        }
    }

    private func stopCommandMode() {
        guard isCommandMode else { return }
        isCommandMode = false
        DispatchQueue.main.async { [weak self] in
            self?.onCommandModeStop?()
        }
    }
}

// Free function required for CGEvent tap callback (can't use a closure)
private func hotkeyCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    // Re-enable the tap if macOS disabled it due to timeout
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = HotkeyManager.shared?.eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    if let manager = HotkeyManager.shared {
        let consumed = manager.handleEvent(event)
        if consumed {
            return nil
        }
    }

    return Unmanaged.passUnretained(event)
}
