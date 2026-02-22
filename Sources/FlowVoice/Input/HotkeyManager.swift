import Cocoa
import Carbon

final class HotkeyManager {
    // Callbacks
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

    // Store a reference so the C callback can reach back to us
    private static var shared: HotkeyManager?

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
            Failed to create event tap.
            Please grant Accessibility permission:
            System Settings > Privacy & Security > Accessibility > FlowVoice
            """)
            return
        }

        eventTap = tap

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        HotkeyManager.shared = nil
    }

    fileprivate func handleEvent(_ event: CGEvent) -> Bool {
        let type = event.type

        // Handle Fn (Globe) key via flagsChanged
        if type == .flagsChanged {
            let flags = event.flags
            let fnDown = flags.contains(.maskSecondaryFn)

            if fnDown && !isFnPressed {
                // Fn key pressed down
                isFnPressed = true
                fnPressedTime = Date()

                if activationMode == .pushToTalk {
                    startRecording()
                }
            } else if !fnDown && isFnPressed {
                // Fn key released
                isFnPressed = false

                if activationMode == .pushToTalk {
                    if isRecording {
                        stopRecording()
                    }
                    if isCommandMode {
                        stopCommandMode()
                    }
                } else if activationMode == .toggle {
                    // Toggle mode: quick press toggles recording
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

            // 'C' key = keycode 8
            if keyCode == 8 {
                if !isCommandMode {
                    startCommandMode()
                }
                return true // Consume the event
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
        // Stop normal recording if active
        if isRecording {
            stopRecording()
        }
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

private func hotkeyCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    // If the tap is disabled, re-enable it
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = HotkeyManager.shared?.eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passRetained(event)
    }

    if let manager = HotkeyManager.shared {
        let consumed = manager.handleEvent(event)
        if consumed {
            return nil
        }
    }

    return Unmanaged.passRetained(event)
}
