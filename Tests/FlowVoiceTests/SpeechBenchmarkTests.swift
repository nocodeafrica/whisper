import AVFoundation
import XCTest

@testable import FlowVoice

/// Public fixture format is signed little-endian 16-bit mono PCM at 16 kHz.
enum PublicSpeechFixture {
    static func directory() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["FLOWVOICE_TEST_PCM_DIR"] else {
            throw XCTSkip("Set FLOWVOICE_TEST_PCM_DIR to the public 16 kHz PCM fixture directory.")
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func samples(in directory: URL, named name: String) throws -> [Float] {
        let data = try Data(contentsOf: directory.appendingPathComponent(name + ".pcm"))
        guard data.count.isMultiple(of: 2) else { throw CocoaError(.fileReadCorruptFile) }
        return stride(from: 0, to: data.count, by: 2).map { i in
            let bits = UInt16(data[i]) | (UInt16(data[i + 1]) << 8)
            return Float(Int16(bitPattern: bits)) / 32768
        }
    }

    static func wav(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard file.processingFormat.sampleRate == Double(SpeechWindow.rate),
            file.processingFormat.channelCount == 1,
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { throw CocoaError(.fileReadCorruptFile) }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }
}

final class SpeechBenchmarkTests: XCTestCase {
    func testFluidPublicSpeechBenchmark() async throws {
        let folder = try PublicSpeechFixture.directory()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "pcm" && $0.lastPathComponent.hasPrefix("eng-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(files.isEmpty, "Public English PCM fixtures are required.")
        let engine = TranscriptionEngine()
        let loadStart = ProcessInfo.processInfo.systemUptime
        try await engine.loadModel()
        let loadTime = ProcessInfo.processInfo.systemUptime - loadStart
        var report = "clip\taudio_seconds\tdecode_seconds\ttext\n"
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            let samples = try PublicSpeechFixture.samples(in: folder, named: name)
            XCTAssertFalse(samples.isEmpty, name)
            let started = ProcessInfo.processInfo.systemUptime
            let text = try await engine.transcribe(audioSamples: samples, language: "en")
            let elapsed = ProcessInfo.processInfo.systemUptime - started
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name)
            let clean = text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
            report += "\(name)\t\(Double(samples.count) / Double(SpeechWindow.rate))\t\(elapsed)\t\(clean)\n"
        }
        print("Fluid Mini load seconds: \(loadTime)\n\(report)")
        if let path = ProcessInfo.processInfo.environment["FLOWVOICE_BENCHMARK_TSV"] {
            let output = URL(fileURLWithPath: path).standardizedFileURL
            let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().standardizedFileURL.path
            guard !output.path.hasPrefix(repo + "/"), output.path != repo else {
                throw CocoaError(.fileWriteNoPermission)
            }
            try report.write(to: output, atomically: true, encoding: .utf8)
        }
    }
}
