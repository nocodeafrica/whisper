import AVFoundation
import Accelerate

final class AudioEngine {
    private var audioEngine: AVAudioEngine?
    private var audioSamples: [Float] = []
    private let sampleRate: Double = 16000.0
    private let lock = NSLock()

    var onAudioLevel: ((Float) -> Void)?

    var isRunning: Bool {
        audioEngine?.isRunning ?? false
    }

    /// Request microphone permission explicitly. Returns true if granted.
    @MainActor
    static func requestMicrophonePermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    func startRecording() throws {
        // Check mic permission synchronously — caller should have requested beforehand
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        guard status == .authorized else {
            throw AudioEngineError.microphoneAccessDenied
        }

        audioSamples = []

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode

        let inputFormat = inputNode.outputFormat(forBus: 0)

        let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        )!

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioEngineError.converterCreationFailed
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.processAudioBuffer(buffer, converter: converter, targetFormat: targetFormat)
        }

        engine.prepare()
        try engine.start()
        self.audioEngine = engine
    }

    func stopRecording() -> [Float] {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil

        lock.lock()
        let samples = audioSamples
        lock.unlock()

        return samples
    }

    func getCurrentSamples() -> [Float] {
        lock.lock()
        let samples = audioSamples
        lock.unlock()
        return samples
    }

    private func processAudioBuffer(
        _ buffer: AVAudioPCMBuffer,
        converter: AVAudioConverter,
        targetFormat: AVAudioFormat
    ) {
        let frameCount = AVAudioFrameCount(
            Double(buffer.frameLength) * sampleRate / buffer.format.sampleRate
        )
        guard frameCount > 0 else { return }

        guard let convertedBuffer = AVAudioPCMBuffer(
            pcmFormat: targetFormat,
            frameCapacity: frameCount
        ) else { return }

        var error: NSError?
        var inputConsumed = false

        converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
            if inputConsumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputConsumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        if let error {
            print("Audio conversion error: \(error)")
            return
        }

        guard let channelData = convertedBuffer.floatChannelData?[0] else { return }
        let frameLength = Int(convertedBuffer.frameLength)

        let samples = Array(UnsafeBufferPointer(start: channelData, count: frameLength))

        lock.lock()
        audioSamples.append(contentsOf: samples)
        lock.unlock()

        // Calculate RMS level for the visual indicator
        var rms: Float = 0
        vDSP_measqv(channelData, 1, &rms, vDSP_Length(frameLength))
        rms = sqrtf(rms)
        
        // Use logarithmic scaling for much better sensitivity at low volumes
        // This makes quiet speech very visible while loud speech still peaks
        let minDb: Float = -50.0
        let dbValue = rms > 0 ? 20 * log10f(rms) : minDb
        let normalized = max(0, min(1, (dbValue - minDb) / (-minDb)))
        // Apply a power curve to make it even more responsive at low levels
        let level = powf(normalized, 0.6)

        DispatchQueue.main.async { [weak self] in
            self?.onAudioLevel?(level)
        }
    }
}

enum AudioEngineError: LocalizedError {
    case converterCreationFailed
    case microphoneAccessDenied

    var errorDescription: String? {
        switch self {
        case .converterCreationFailed:
            return "Failed to create audio format converter"
        case .microphoneAccessDenied:
            return "Microphone access is required. Please enable it in System Settings > Privacy & Security > Microphone."
        }
    }
}
