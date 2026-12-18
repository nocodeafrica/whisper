import Cocoa
import SwiftUI

/// Store the center of the pill in screen coordinates, independent of the size
/// of the waveform and the placement of the history card.
struct RecorderPlacement {
    let frame: CGRect
    let opensBelow: Bool

    static func resolve(center: CGPoint?, size: CGSize, expanded: Bool, screens: [CGRect]) -> Self {
        let fallback = screens.first ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let target = center.flatMap { point in
            screens.first { $0.contains(point) }
                ?? screens.first {
                    // A center over the Dock or menu bar should settle against that
                    // edge. Only fall back to the main screen if the pill is gone.
                    $0.insetBy(dx: -size.width / 2, dy: -32).contains(point)
                }
        }
        let screen = target ?? fallback
        let point = (target != nil ? center : nil) ?? CGPoint(x: screen.midX, y: screen.minY + 40)
        let below = expanded && point.y + size.height - 32 > screen.maxY && point.y > screen.midY
        let anchorY: CGFloat = expanded ? (below ? size.height - 32 : 32) : size.height / 2
        let origin = CGPoint(
            x: min(max(point.x - size.width / 2, screen.minX), screen.maxX - size.width),
            y: min(max(point.y - anchorY, screen.minY), screen.maxY - size.height))
        return Self(frame: CGRect(origin: origin, size: size), opensBelow: below)
    }

    static func anchor(frame: CGRect, expanded: Bool, opensBelow: Bool) -> CGPoint {
        CGPoint(x: frame.midX, y: expanded ? (opensBelow ? frame.maxY - 32 : frame.minY + 32) : frame.midY)
    }
}

/// Handle only the waveform and timer. The disclosure, cancel and finish buttons
/// remain ordinary buttons. A drag can never also start a recording on mouse-up.
final class RecorderHandle: NSView {
    var click: (() -> Void)?
    var moved: ((NSRect) -> Void)?
    private var press: (point: CGPoint, origin: CGPoint)?
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragging = false
        press = (window.convertPoint(toScreen: event.locationInWindow), window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let window else { return }
        let now = window.convertPoint(toScreen: event.locationInWindow)
        let dx = now.x - press.point.x
        let dy = now.y - press.point.y
        guard dragging || hypot(dx, dy) >= 3 else { return }
        dragging = true
        NSCursor.closedHand.set()
        window.setFrameOrigin(CGPoint(x: press.origin.x + dx, y: press.origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        guard press != nil, let window else { return }
        press = nil
        if dragging {
            dragging = false
            NSCursor.openHand.set()
            moved?(window.frame)
        } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
            click?()
        }
    }
}

struct RecorderDrag: NSViewRepresentable {
    let app: AppDelegate
    let click: () -> Void
    func makeNSView(context: Context) -> RecorderHandle { RecorderHandle(frame: .zero) }
    func updateNSView(_ view: RecorderHandle, context: Context) {
        view.click = click
        view.moved = { [weak app] frame in app?.saveRecorderFrame(frame) }
    }
}

@MainActor
final class DockWidgetController {
    private var panel: NSPanel?
    private weak var app: AppDelegate?

    func attach(to app: AppDelegate) {
        self.app = app
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        let host = NSHostingView(rootView: DockWidget(app: app))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        update()
    }

    func update() {
        guard let app, let panel else { return }
        let state = app.appState
        guard state.showDock || state.recordingState != .idle else {
            panel.orderOut(nil)
            return
        }
        let placement = RecorderPlacement.resolve(
            center: state.recorderCenter, size: DockWidget.size(for: state),
            expanded: state.recordingState == .idle && state.isDockExpanded,
            screens: NSScreen.screens.map(\.visibleFrame))
        state.dockOpensBelow = placement.opensBelow
        panel.setFrame(placement.frame, display: true)
        panel.orderFrontRegardless()
    }
}
