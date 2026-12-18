import WhisperKit
import XCTest

@testable import FlowVoice

final class SpeechBenchmarkTests: XCTestCase {
    func testModelSpeed() async throws {
        guard let requested = ProcessInfo.processInfo.environment["FLOWVOICE_BENCHMARK"] else {
            throw XCTSkip("Opt in with FLOWVOICE_BENCHMARK=small,medium after downloading the models.")
        }
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".build/checkouts/WhisperKit/Tests/WhisperKitTests/Resources")
        let clip = try AudioProcessor.loadAudioAsFloatArray(fromPath: folder.appending(path: "ted_60.m4a").path)
        let short = try AudioProcessor.loadAudioAsFloatArray(fromPath: folder.appending(path: "jfk.wav").path)
        for name in requested.split(separator: ",") {
            let model = try XCTUnwrap(WhisperModel(rawValue: String(name)))
            _ = try XCTUnwrap(TranscriptionEngine.localFolder(for: model))
            let engine = TranscriptionEngine()
            let loading = ProcessInfo.processInfo.systemUptime
            try await engine.loadModel(model)
            let loaded = ProcessInfo.processInfo.systemUptime - loading
            let rate = Double(SpeechWindow.rate)
            for (index, samples) in [short, clip].enumerated() {
                var elapsed: [Double] = []
                var cursor = 0
                var draft = TranscriptDraft(id: UUID(), date: Date(), language: "en", model: model)
                var text: [String] = []
                var behind = 0.0
                let started = ProcessInfo.processInfo.systemUptime
                while cursor < samples.count {
                    let limit = min(cursor + SpeechWindow.limit, samples.count)
                    let next = try XCTUnwrap(
                        SpeechWindow.next(Array(samples[cursor..<limit]), finishing: limit == samples.count))
                    let before = ProcessInfo.processInfo.systemUptime
                    let decoded = try await engine.recognize(next, language: "en")
                    let seconds = ProcessInfo.processInfo.systemUptime - before
                    elapsed.append(seconds)
                    XCTAssertGreaterThan(decoded.consumed, 0)
                    XCTAssertLessThanOrEqual(decoded.consumed, next.samples.count)
                    cursor += decoded.consumed
                    draft.parts.append(TranscriptPart(end: cursor, text: decoded.text, continuous: next.continuous))
                    text.append(draft.phrase(at: draft.parts.count - 1))
                    if seconds > Double(decoded.consumed) / rate { behind += 1 }
                }
                let runTime = ProcessInfo.processInfo.systemUptime - started
                let audioTime = Double(samples.count) / rate
                let transcript = text.joined(separator: " ").lowercased()
                print(
                    "BENCH \(model.rawValue) load=\(loaded) audio=\(audioTime) decode=\(runTime) factor=\(audioTime/runTime) chunks=\(elapsed.count) worst=\(elapsed.max() ?? 0) slower=\(behind) last=\(elapsed.last ?? 0) words=\(transcript.split(separator:" ").count)"
                )
                XCTAssertEqual(cursor, samples.count)
                if index == 0 {
                    print("Boundary check: \(text)")
                    XCTAssertFalse(transcript.contains("what your what your"))
                    XCTAssertTrue(transcript.contains("country"))
                    XCTAssertTrue(transcript.contains("ask"))
                } else {
                    XCTAssertGreaterThan(text.count, 6)
                    XCTAssertGreaterThan(transcript.split(separator: " ").count, 60)
                }
            }
            engine.unloadModel()
        }
    }
}
