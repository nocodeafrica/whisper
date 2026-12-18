import SwiftUI
import XCTest

@testable import FlowVoice

final class RecorderPositionTests: XCTestCase {
    func testPlacementPersistsThroughResizeAndDisplayChanges() throws {
        let domain = "FlowVoicePositionTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = SettingsManager(defaults: defaults)
        let main = CGRect(x: 0, y: 32, width: 1400, height: 800)
        let other = CGRect(x: -1200, y: -100, width: 1200, height: 850)
        let center = CGPoint(x: -565, y: 660)
        XCTAssertNil(settings.floatingPanelPosition)
        settings.floatingPanelPosition = center
        let restored = SettingsManager(defaults: defaults)
        XCTAssertEqual(restored.floatingPanelPosition, center)
        for size in [CGSize(width: 173, height: 64), CGSize(width: 272, height: 78), CGSize(width: 362, height: 352)] {
            let expanded = size.height > 200
            let p = RecorderPlacement.resolve(
                center: restored.floatingPanelPosition, size: size, expanded: expanded, screens: [main, other])
            XCTAssertTrue(other.contains(p.frame))
            XCTAssertEqual(p.opensBelow, expanded)
            XCTAssertEqual(
                RecorderPlacement.anchor(frame: p.frame, expanded: expanded, opensBelow: p.opensBelow), center)
            let unplugged = RecorderPlacement.resolve(center: center, size: size, expanded: expanded, screens: [main])
            XCTAssertTrue(main.contains(unplugged.frame))
            XCTAssertEqual(unplugged.frame.midX, main.midX)
            let corner = RecorderPlacement.resolve(
                center: CGPoint(x: 1, y: 33), size: size, expanded: expanded, screens: [main])
            XCTAssertTrue(main.contains(corner.frame))
            let aboveMenuBar = RecorderPlacement.resolve(
                center: CGPoint(x: -510, y: 762), size: size, expanded: expanded, screens: [main, other])
            XCTAssertTrue(other.contains(aboveMenuBar.frame))
            XCTAssertEqual(aboveMenuBar.frame.midX, -510)
        }
        restored.floatingPanelPosition = nil
        XCTAssertNil(settings.floatingPanelPosition)
    }

    @MainActor func testNativeDragDoesNotClick() async throws {
        guard ProcessInfo.processInfo.environment["FLOWVOICE_SNAPSHOTS"] != nil else {
            throw XCTSkip("Offscreen AppKit test")
        }
        _ = NSApplication.shared
        Flow.registerFont()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let domain = "FlowVoiceDragTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let app = AppDelegate(
            dictionary: PersonalDictionary(directory: folder), settings: SettingsManager(defaults: defaults))
        let state = app.appState
        for mode in [RecordingState.idle, .recording, .transcribing] {
            state.recordingState = mode
            state.recordingStartTime = Date()
            let size = DockWidget.size(for: state)
            let origin = CGPoint(x: -10000, y: -10000)
            let panel = NSPanel(
                contentRect: NSRect(origin: origin, size: size), styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: DockWidget(app: app))
            host.sizingOptions = []
            panel.contentView = host
            panel.orderBack(nil)
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
                panel.close()
            }
            try await Task.sleep(for: .milliseconds(150))
            host.layoutSubtreeIfNeeded()
            let point = CGPoint(x: size.width / 2, y: size.height / 2)
            let target = try XCTUnwrap(
                host.hitTest(point) as? RecorderHandle, "The waveform must receive drags in \(mode)")
            if mode == .recording {
                XCTAssertTrue(
                    host.hitTest(CGPoint(x: point.x + 52, y: point.y)) === target, "The timer is draggable too")
            }
            var actions = 0
            target.click = { actions += 1 }
            func send(_ type: NSEvent.EventType, delta: CGPoint = .zero) throws {
                let screen = CGPoint(x: origin.x + point.x + delta.x, y: origin.y + point.y + delta.y)
                let event = try XCTUnwrap(
                    NSEvent.mouseEvent(
                        with: type, location: panel.convertPoint(fromScreen: screen), modifierFlags: [], timestamp: 0,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                panel.sendEvent(event)
            }
            try send(.leftMouseDown)
            try send(.leftMouseUp)
            XCTAssertEqual(actions, 1)
            try send(.leftMouseDown)
            try send(.leftMouseDragged, delta: CGPoint(x: 30, y: -15))
            try send(.leftMouseDragged, delta: CGPoint(x: 60, y: 30))
            try send(.leftMouseUp, delta: CGPoint(x: 60, y: 30))
            XCTAssertEqual(actions, 1)
            XCTAssertEqual(panel.frame.origin, CGPoint(x: origin.x + 60, y: origin.y + 30))
            XCTAssertEqual(state.recorderCenter, CGPoint(x: panel.frame.midX, y: panel.frame.midY))
        }
    }
}
