import Cocoa
import SwiftUI

struct ShortcutRecorderView: View {
    @Binding var hotkey: CustomHotkey
    var onStartRecording: (() -> Void)?
    var onStopRecording: (() -> Void)?
    var onChange: ((CustomHotkey) -> Void)?

    @State private var isRecording = false
    @State private var keyMonitor: Any?
    @State private var flagsMonitor: Any?
    @State private var pendingModifierKeyCode: UInt16?

    var body: some View {
        VStack(spacing: 12) {
            // Record button / current shortcut display
            Button {
                if isRecording {
                    cancelRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 8) {
                    if isRecording {
                        Circle()
                            .fill(.red)
                            .frame(width: 6, height: 6)
                        Text("Press any key or combo...")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.orange)
                    } else {
                        Image(systemName: "keyboard")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(hotkey.displayName)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isRecording ? Color.orange.opacity(0.1) : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isRecording ? Color.orange.opacity(0.5) : Color.primary.opacity(0.1), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            if isRecording {
                Text("Press Escape to cancel")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            // Quick presets
            VStack(alignment: .leading, spacing: 6) {
                Text("Quick presets")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)

                // Row 1
                HStack(spacing: 6) {
                    ForEach(Array(CustomHotkey.presets.prefix(3)), id: \.keyCode) { preset in
                        presetButton(preset)
                    }
                }
                // Row 2
                HStack(spacing: 6) {
                    ForEach(Array(CustomHotkey.presets.suffix(from: 3)), id: \.keyCode) { preset in
                        presetButton(preset)
                    }
                }
            }
        }
        .onDisappear {
            if isRecording {
                cancelRecording()
            }
        }
    }

    private func presetButton(_ preset: CustomHotkey) -> some View {
        Button {
            hotkey = preset
            onChange?(preset)
        } label: {
            Text(preset.shortLabel)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(hotkey == preset ? Flow.orange.opacity(0.12) : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(hotkey == preset ? Flow.orange.opacity(0.3) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Recording

    private func startRecording() {
        isRecording = true
        pendingModifierKeyCode = nil
        onStartRecording?()

        // Monitor for regular key presses (modifier+key combos or standalone keys)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {  // Escape - cancel
                cancelRecording()
                return nil
            }

            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let displayName = Self.buildDisplayName(keyCode: event.keyCode, modifiers: modifiers)
            pendingModifierKeyCode = nil

            let newHotkey = CustomHotkey(
                keyCode: Int64(event.keyCode),
                modifierFlags: Self.toCGEventFlags(modifiers),
                isModifierOnly: false,
                displayName: displayName
            )
            hotkey = newHotkey
            onChange?(newHotkey)
            stopRecording()
            return nil  // consume the event
        }

        // Monitor for modifier-only presses
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if !modifiers.isEmpty {
                // Modifier pressed down - remember which key
                pendingModifierKeyCode = event.keyCode
            } else if let keyCode = pendingModifierKeyCode {
                // All modifiers released after a press - save as modifier-only
                let flag = Self.modifierFlag(for: keyCode)
                let name = Self.modifierKeyName(for: keyCode)

                let newHotkey = CustomHotkey(
                    keyCode: Int64(keyCode),
                    modifierFlags: flag,
                    isModifierOnly: true,
                    displayName: name
                )
                hotkey = newHotkey
                onChange?(newHotkey)
                stopRecording()
                pendingModifierKeyCode = nil
            }

            return event
        }
    }

    private func stopRecording() {
        isRecording = false
        removeMonitors()
        onStopRecording?()
    }

    private func cancelRecording() {
        isRecording = false
        removeMonitors()
        onStopRecording?()
    }

    private func removeMonitors() {
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
        if let m = flagsMonitor {
            NSEvent.removeMonitor(m)
            flagsMonitor = nil
        }
    }

    // MARK: - Key Name Helpers

    static func modifierFlag(for keyCode: UInt16) -> UInt64 {
        switch keyCode {
        case 54, 55: return CGEventFlags.maskCommand.rawValue
        case 56, 60: return CGEventFlags.maskShift.rawValue
        case 58, 61: return CGEventFlags.maskAlternate.rawValue
        case 59, 62: return CGEventFlags.maskControl.rawValue
        case 63: return CGEventFlags.maskSecondaryFn.rawValue
        case 57: return CGEventFlags.maskAlphaShift.rawValue
        default: return 0
        }
    }

    static func modifierKeyName(for keyCode: UInt16) -> String {
        switch keyCode {
        case 54: return "Right ⌘ Command"
        case 55: return "Left ⌘ Command"
        case 56: return "Left ⇧ Shift"
        case 57: return "⇪ Caps Lock"
        case 58: return "Left ⌥ Option"
        case 59: return "Left ⌃ Control"
        case 60: return "Right ⇧ Shift"
        case 61: return "Right ⌥ Option"
        case 62: return "Right ⌃ Control"
        case 63: return "Globe (Fn)"
        default: return "Key \(keyCode)"
        }
    }

    static func regularKeyName(for keyCode: UInt16) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "Tab"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "Delete"
        case 53: return "Escape"
        case 76: return "Enter"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 105: return "F13"
        case 107: return "F14"
        case 109: return "F10"
        case 111: return "F12"
        case 113: return "F15"
        case 114: return "F16"
        case 115: return "Home"
        case 116: return "Page Up"
        case 117: return "Forward Delete"
        case 118: return "F4"
        case 119: return "End"
        case 120: return "F2"
        case 121: return "Page Down"
        case 122: return "F1"
        case 123: return "Left Arrow"
        case 124: return "Right Arrow"
        case 125: return "Down Arrow"
        case 126: return "Up Arrow"
        default: return "Key \(keyCode)"
        }
    }

    static func toCGEventFlags(_ nsFlags: NSEvent.ModifierFlags) -> UInt64 {
        var cgFlags: UInt64 = 0
        if nsFlags.contains(.shift) { cgFlags |= CGEventFlags.maskShift.rawValue }
        if nsFlags.contains(.control) { cgFlags |= CGEventFlags.maskControl.rawValue }
        if nsFlags.contains(.option) { cgFlags |= CGEventFlags.maskAlternate.rawValue }
        if nsFlags.contains(.command) { cgFlags |= CGEventFlags.maskCommand.rawValue }
        if nsFlags.contains(.function) { cgFlags |= CGEventFlags.maskSecondaryFn.rawValue }
        return cgFlags
    }

    static func modifierSymbols(_ flags: UInt64) -> String {
        var parts: [String] = []
        if flags & CGEventFlags.maskControl.rawValue != 0 { parts.append("⌃") }
        if flags & CGEventFlags.maskAlternate.rawValue != 0 { parts.append("⌥") }
        if flags & CGEventFlags.maskShift.rawValue != 0 { parts.append("⇧") }
        if flags & CGEventFlags.maskCommand.rawValue != 0 { parts.append("⌘") }
        if flags & CGEventFlags.maskSecondaryFn.rawValue != 0 { parts.append("Fn") }
        return parts.joined()
    }

    static func buildDisplayName(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> String {
        let cgFlags = toCGEventFlags(modifiers)
        let modStr = modifierSymbols(cgFlags)
        let keyStr = regularKeyName(for: keyCode)
        if modStr.isEmpty {
            return keyStr
        }
        return "\(modStr) + \(keyStr)"
    }
}

struct ShortcutsView: FlowSurface {
    let app: AppDelegate
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "Shortcuts") {
                Button("Reset shortcuts", systemImage: "arrow.counterclockwise") {
                    app.setKeys(hold: .default, tap: .leftControl)
                }
                .buttonStyle(FlowButton()).disabled(state.isRecording)
            }
            HStack(spacing: 16) {
                largeKey(state.holdKey.keyLabel, color: Color(hex: "#464342"))
                Image(systemName: "plus").foregroundStyle(.white.opacity(0.7))
                largeKey("C", color: Flow.orange)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Speak an edit").heading(19)
                    Text("Select text, hold \(state.holdKey.keyLabel) + C, then say how you want it changed.")
                        .font(.flow(13.5)).foregroundStyle(.white.opacity(0.82))
                    Button("See an example  →") {
                        state.commandIndex = 4
                        app.open(.commands)
                    }
                    .foregroundStyle(Color(hex: "#FF9D78")).font(.flow(13, .medium))
                }.padding(.leading, 20)
                Spacer()
            }.padding(30).foregroundStyle(.white).background(Flow.coal, in: RoundedRectangle(cornerRadius: 17))
            Text("Dictation").heading(17).padding(.top, 26)
            PreferenceRow(title: "Push to talk", detail: "Hold to record and release to finish.") { shortcut(true) }
            Divider()
            PreferenceRow(title: "Hands-free recording", detail: "Press once to start and again to finish.") {
                shortcut(false)
            }
            Divider()
            PreferenceRow(title: "Voice command", detail: "Uses your push-to-talk key.") {
                HStack {
                    KeyCap(key: state.holdKey.keyLabel)
                    KeyCap(key: "C")
                }
            }
            Divider()
            PreferenceRow(
                title: "Stop without inserting",
                detail: "Keeps a draft after ten seconds. Shorter dictations are discarded."
            ) { KeyCap(key: "esc") }
            if let note = state.holdKey.setupNote ?? state.tapKey.setupNote { FlowNote(text: note, icon: "keyboard") }
        }
    }
    func shortcut(_ hold: Bool) -> some View {
        Button {
            state.sheet = .shortcut(hold: hold)
        } label: {
            HStack {
                Text(hold ? state.holdKey.keyLabel : state.tapKey.keyLabel)
                Image(systemName: "pencil")
            }
        }.buttonStyle(FlowButton()).disabled(state.isRecording)
    }
    func largeKey(_ name: String, color: Color) -> some View {
        Text(name).font(.flow(18, .semibold)).lineLimit(2).padding(.horizontal, 14).frame(
            minWidth: 62, maxWidth: 138, minHeight: 62
        )
        .fixedSize(horizontal: true, vertical: false)
        .background(color.gradient, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.18)))
        .shadow(color: .black.opacity(0.6), radius: 3, y: 5)
    }
}

struct ShortcutSheet: FlowSurface {
    let app: AppDelegate
    let hold: Bool
    @State private var draft = CustomHotkey.default
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let collision = draft.conflicts(with: hold ? state.tapKey : state.holdKey)
        VStack(alignment: .leading, spacing: 18) {
            SheetTitle(title: hold ? "Push to talk" : "Hands-free recording")
            ShortcutRecorderView(
                hotkey: $draft, onStartRecording: { app.captureKeys(true) }, onStopRecording: { app.captureKeys(false) }
            )
            if collision { Text("That shortcut is already in use.").foregroundStyle(.red) }
            HStack {
                Button("Use Globe (fn)") { draft = .fnGlobe }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(FlowButton())
                Button("Save shortcut") {
                    app.setKeys(hold: hold ? draft : state.holdKey, tap: hold ? state.tapKey : draft)
                    dismiss()
                }.buttonStyle(FlowButton(primary: true)).disabled(collision || state.isShortcutCapture)
            }
        }.frame(width: 420).onAppear { draft = hold ? state.holdKey : state.tapKey }
            .onDisappear { app.captureKeys(false) }
    }
}
