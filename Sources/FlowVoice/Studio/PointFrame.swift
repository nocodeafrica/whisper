import AppKit
import ScreenCaptureKit

struct PointFrame: Codable, Identifiable, Equatable {
    var id = UUID()
    let number: Int
    let sample: Int
    let app: String
    let surroundingText: String
    let jpeg: Data
    var timestamp: String { Flow.duration(Double(sample) / Double(SpeechWindow.rate)) }
    var caption: String {
        "Mark \(number) · \(timestamp) · \(app)" + (surroundingText.isEmpty ? "" : " · “\(surroundingText)”")
    }

    static func crop(at p: CGPoint, in size: CGSize) -> CGRect {
        let w = min(680, size.width)
        let h = min(420, size.height)
        return CGRect(
            x: min(size.width - w, max(0, p.x - w / 2)), y: min(size.height - h, max(0, p.y - h / 2)), width: w,
            height: h)
    }

    /// Look up the element label, never the field value or the text selection.
    @MainActor private static func targetName(at point: CGPoint) -> String? {
        guard AXIsProcessTrusted(), let height = NSScreen.screens.first?.frame.height else { return nil }
        var target: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(
                AXUIElementCreateSystemWide(), Float(point.x), Float(height - point.y), &target) == .success,
            let target
        else { return nil }
        AXUIElementSetMessagingTimeout(target, 0.2)
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXRoleDescriptionAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(target, key as CFString, &value) == .success,
                let string = value as? String, !string.trimmed.isEmpty
            {
                return string.trimmed.prefixString(90)
            }
        }
        return nil
    }

    @MainActor static func capture(number: Int, sample: Int, trail: [CGPoint]) async throws -> PointFrame {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw StudioError.capture
        }
        let mouse = NSEvent.mouseLocation
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Mac"
        let name = targetName(at: mouse).map { app + " · " + $0 } ?? app
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
            let displayID = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
        else { throw StudioError.capture }
        let bounds = screen.frame
        func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - bounds.minX, y: bounds.maxY - point.y) }
        let region = crop(at: local(mouse), in: bounds.size)
        let list = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = list.displays.first(where: { $0.displayID == displayID }) else { throw StudioError.capture }
        let config = SCStreamConfiguration()
        config.sourceRect = region
        config.showsCursor = false
        config.width = Int(region.width * 2)
        config.height = Int(region.height * 2)
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let hit = local(mouse)
        let point = CGPoint(x: hit.x - region.minX, y: region.maxY - hit.y)
        let path = trail.map(local).filter(region.contains).map {
            CGPoint(x: $0.x - region.minX, y: region.maxY - $0.y)
        }
        let jpeg = try annotate(image, size: region.size, point: point, trail: path, number: number)
        return PointFrame(number: number, sample: sample, app: name, surroundingText: "", jpeg: jpeg)
    }

    @MainActor static func annotate(_ image: CGImage, size: CGSize, point: CGPoint, trail: [CGPoint], number: Int)
        throws -> Data
    {
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { throw StudioError.capture }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: 2, y: 2)
        context.cgContext.draw(image, in: CGRect(origin: .zero, size: size))
        let orange = NSColor(red: 0.98, green: 0.28, blue: 0.09, alpha: 1)
        let trace = NSBezierPath()
        trace.lineCapStyle = .round
        trace.lineJoinStyle = .round
        if let first = trail.first {
            trace.move(to: first)
            for q in trail.dropFirst() { trace.line(to: q) }
            trace.line(to: point)
            NSColor.white.setStroke()
            trace.lineWidth = 5
            trace.stroke()
            orange.setStroke()
            trace.lineWidth = 3
            trace.stroke()
        }
        let ring = NSBezierPath(ovalIn: CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24))
        NSColor.white.setStroke()
        ring.lineWidth = 6
        ring.stroke()
        orange.setStroke()
        ring.lineWidth = 3
        ring.stroke()
        let badge = CGRect(
            x: min(size.width - 31, max(3, point.x + 10)), y: min(size.height - 31, max(3, point.y + 10)), width: 28,
            height: 28)
        orange.setFill()
        NSBezierPath(ovalIn: badge).fill()
        let label = NSAttributedString(
            string: String(number),
            attributes: [.font: NSFont.boldSystemFont(ofSize: 16), .foregroundColor: NSColor.white])
        label.draw(at: NSPoint(x: badge.midX - label.size().width / 2, y: badge.midY - label.size().height / 2))
        context.flushGraphics()
        guard let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else {
            throw StudioError.capture
        }
        return data
    }
    func synchronized(with draft: TranscriptDraft) -> Self {
        let nearest = draft.parts.firstIndex(where: { $0.end >= sample }) ?? draft.parts.indices.last
        let quote = nearest.map { draft.phrase(at: $0) } ?? ""
        return PointFrame(id: id, number: number, sample: sample, app: app, surroundingText: quote, jpeg: jpeg)
    }
    static func export(_ frames: [PointFrame], brief: String, to directory: URL) throws {
        let fm = FileManager.default
        let folder = directory.appending(path: "FlowVoice review \(UUID().uuidString.prefix(8))")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var file = brief
        for frame in frames {
            let name = "mark-\(frame.number).jpg"
            try frame.jpeg.write(to: folder.appending(path: name), options: .withoutOverwriting)
            file += "\n\n\(frame.caption)\n\n![Mark \(frame.number)](\(name))"
        }
        try Data(file.utf8).write(to: folder.appending(path: "Brief.md"), options: .withoutOverwriting)
    }
}

extension RecordingJournal {
    func storeMark(_ frame: PointFrame, draft: UUID) throws {
        let file = folder(draft).appending(path: "mark-\(frame.number).json")
        try JSONEncoder().encode(frame).write(to: file, options: .atomic)
    }
    func marks(_ draft: TranscriptDraft) throws -> [PointFrame] {
        guard draft.plan?.purpose == .point else { return [] }
        return try (1...12).compactMap { index in
            let path = folder(draft.id).appending(path: "mark-\(index).json")
            guard FileManager.default.fileExists(atPath: path.path) else { return nil }
            return try JSONDecoder().decode(PointFrame.self, from: Data(contentsOf: path)).synchronized(with: draft)
        }
    }
}
