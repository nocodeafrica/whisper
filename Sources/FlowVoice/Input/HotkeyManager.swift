import Cocoa

final class HotkeyManager {
    // Callbacks (called on the main thread)
    var onRecordingStart: (() -> Void)?
    var onRecordingStop: (() -> Void)?
    var onCommandModeStart: (() -> Void)?
    var onCommandModeStop: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isFnPressed = false
    private var fnPressedTime: Date?
    private var isRecording = false
    private var isCommandMode = false

    private var activationMode: ActivationMode = .pushToTalk

    // Static reference so the C function pointer callback can reach this instance
    fileprivate static var shared: HotkeyManager?

    // Fn/Globe key virtual keycode
    private static let fnKeyCode: Int64 = 63 // 0x3F

    func setActivationMode(_ mode: ActivationMode) {
        self.activationMode = mode
    }

    func start() {
        HotkeyManager.shared = self

        let eventMask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: hotkeyCallback,
            userInfo: nil
        ) else {
            print("""
            [FlowVoice] Failed to create event tap.
            Please grant Accessibility permission:
              System Settings > Privacy & Security > Accessibility > FlowVoice

            Also ensure Globe (Fn) key is set to "Do Nothing":
              System Settings > Keyboard > "Press Globe key to" > Do Nothing
            """)
            return
        }

        eventTap = tap

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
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
        let type = event.type

        // Handle Fn (Globe) key via flagsChanged
        if type == .flagsChanged {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

            // Only react to the Fn/Globe key itself (keycode 63),
            // not other modifiers that happen to have the secondaryFn flag
            guard keyCode == Self.fnKeyCode else { return false }

            let fnDown = event.flags.contains(.maskSecondaryFn)

            if fnDown && !isFnPressed {
                // Fn key pressed down
                isFnPressed = true
                fnPressedTime = Date()

                if activationMode == .pushToTalk && !isCommandMode {
                    startRecording()
                }
            } else if !fnDown && isFnPressed {
                // Fn key released
                isFnPressed = false

                if activationMode == .pushToTalk {
                    if isCommandMode {
                        stopCommandMode()
                    } else if isRecording {
                        stopRecording()
                    }
                } else if activationMode == .toggle {
                    // Toggle mode: quick tap (<400ms) toggles recording
                    if let pressTime = fnPressedTime,
                       Date().timeIntervalSince(pressTime) < 0.4 {
                        if isRecording {
                            stopRecording()
                        } else {
                            startRecording()
                        }
                    }
                }

                fnPressedTime = nil
            }
            return false // Don't consume flagsChanged events
        }

        // Handle Fn + C for command mode
        if type == .keyDown && isFnPressed {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

            // 'C' key = virtual keycode 8
            if keyCode == 8 {
                if isRecording {
                    // Switch from dictation to command mode
                    stopRecording()
                }
                if !isCommandMode {
                    startCommandMode()
                }
                return true // Consume the event so 'c' doesn't type
            }
        }

        return false
    }

    private func startRecording() {
        guard !isRecording && !isCommandMode else { return }
        isRecording = true
        DispatchQueue.main.async { [weak self] in
            self?.onRecordingStart?()
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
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
