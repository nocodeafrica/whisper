import Accelerate
import Foundation

enum RecordingFailure: LocalizedError {
    case storage, interrupted, invalidAudio, noWords, gaps, history
    var errorDescription: String? {
        switch self {
        case .storage: return "Audio saving stopped. Check free space and review the saved portion."
        case .interrupted: return "Microphone stopped. Review the saved recording on Home."
        case .invalidAudio: return "Couldn’t read the saved audio. Your draft is still available."
        case .noWords: return "No speech recognized. Check the microphone or retry the recording."
        case .gaps: return "Some sections need another pass. Retry the saved audio on Home."
        case .history: return "History couldn’t save this transcript. Your draft is still on this Mac."
        }
    }
}

/// Only the serial writer touches the handle. No disk access or waiting for the
/// recognizer on the audio callback. A slow decoder builds a backlog on disk.
final class RecordingAudio: @unchecked Sendable {
    struct Status {
        var count = 0
        var finished = false
        var failed = false
        var interrupted = false
    }

    private let queue = DispatchQueue(label: "com.flowvoice.audio-journal", qos: .userInitiated)
    private let file: FileHandle
    private let lock = NSLock()
    private var status = Status()
    private var closing = false
    private var pending = 0
    private var written = 0
    private var synced = 0
    private var writeFailed = false  // accessed only on the writer queue

    init(url: URL) throws {
        file = try FileHandle(forWritingTo: url)
    }

    var snapshot: Status { lock.withLock { status } }

    func inputDidFail() {
        lock.withLock { status.interrupted = true }
    }

    func append(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        lock.withLock {
            guard !closing, !status.failed, !status.interrupted else { return }
            // Bound pending memory even if the filesystem stops responding.
            guard pending + samples.count <= 10 * SpeechWindow.rate else {
                status.failed = true
                return
            }
            pending += samples.count
            queue.async { [self] in
                defer { lock.withLock { pending -= samples.count } }
                // Later buffers must never bridge a hole left by a failed write.
                guard !writeFailed else { return }
                do {
                    var scaled = [Float](repeating: 0, count: samples.count)
                    var gain: Float = 32767
                    vDSP_vsmul(samples, 1, &gain, &scaled, 1, vDSP_Length(samples.count))
                    var pcm = [Int16](repeating: 0, count: samples.count)
                    vDSP_vfixr16(scaled, 1, &pcm, 1, vDSP_Length(samples.count))
                    try pcm.withUnsafeBytes { try file.write(contentsOf: Data($0)) }
                    written += samples.count
                    if written - synced >= SpeechWindow.rate {
                        try file.synchronize()
                        synced = written
                    }
                    lock.withLock { status.count = written }
                } catch {
                    writeFailed = true
                    lock.withLock { status.failed = true }
                }
            }
        }
    }

    /// Enqueue the close after all accepted samples. Subscribers see finished
    /// only once the final partial second has reached the file.
    func finish() {
        lock.withLock {
            guard !closing else { return }
            closing = true
            queue.async { [self] in
                do {
                    try file.synchronize()
                    try file.close()
                } catch { lock.withLock { status.failed = true } }
                lock.withLock { status.finished = true }
            }
        }
    }

    func flush() { queue.sync {} }

    static func read(_ file: FileHandle, from start: Int, count: Int) throws -> [Float] {
        guard count > 0 && count <= SpeechWindow.limit, start >= 0 else { throw RecordingFailure.invalidAudio }
        try file.seek(toOffset: UInt64(start) * 2)
        guard let bytes = try file.read(upToCount: count * 2), bytes.count == count * 2 else {
            throw RecordingFailure.invalidAudio
        }
        var pcm = [Int16](repeating: 0, count: count)
        _ = pcm.withUnsafeMutableBytes { bytes.copyBytes(to: $0) }
        var result = [Float](repeating: 0, count: count)
        vDSP_vflt16(pcm, 1, &result, 1, vDSP_Length(count))
        var gain: Float = 1 / 32767
        vDSP_vsmul(result, 1, &gain, &result, 1, vDSP_Length(count))
        return result
    }
}
