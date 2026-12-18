import CoreML
import CryptoKit
import Foundation
import Observation

enum SpeechPack: String, CaseIterable, Identifiable {
    case omni = "Omni"
    case nguni = "Ukuzola"
    case sotho = "Hleba"
    case north = "Hlevetela"
    var id: Self { self }
    var title: String { self == .omni ? "Omnilingual ASR" : rawValue }
    var file: String { self == .omni ? "Omni" : "ggml-\(rawValue)-0.24B.bin" }
    var size: String { self == .omni ? "327 MB" : "488 MB" }
    var languages: [(String, String)] {
        switch self {
        case .nguni: [("zu", "isiZulu"), ("xh", "isiXhosa"), ("nr", "isiNdebele"), ("ss", "siSwati")]
        case .sotho: [("nso", "Sepedi"), ("st", "Sesotho"), ("tn", "Setswana")]
        case .north: [("ts", "Xitsonga"), ("ve", "Tshivenda")]
        case .omni:
            [
                ("ny", "Chichewa"), ("yao", "Chiyao"), ("zu-omni", "isiZulu"), ("xh-omni", "isiXhosa"),
                ("nso-omni", "Sepedi"), ("tn-omni", "Setswana"), ("ts-omni", "Xitsonga"), ("sw-omni", "Kiswahili"),
                ("af-omni", "Afrikaans"),
            ]
        }
    }
    static func pack(_ code: String) -> SpeechPack? {
        allCases.first { $0.languages.contains { $0.0 == code } }
    }
    static let root = URL.applicationSupportDirectory.appending(path: "FlowVoice/Speech", directoryHint: .isDirectory)
    static let modelDir = "OmniASR_CTC_300M_int8.mlmodelc"
    var repository: String { self == .omni ? "aoiandroid/omni-asr-coreml-macos" : "StargateAfrica/\(rawValue)-0.24B" }
    var revision: String {
        switch self {
        case .omni: "0969be4d5db62771ad0233daa40ba7a2e913f3ff"
        case .nguni: "7a69de32324f1ba29673132a8cdd371b17e923b5"
        case .sotho: "97fd0a71f81b1aba203f35cd05f9c58d4ae3b676"
        case .north: "23289ba587955ad6dea96947ae5c131a2e2e0992"
        }
    }
    var files: [(String, String)] {
        switch self {
        case .nguni: [(file, "be381fde9347c375c59e2dba2250e26ca69d7c79b314e10523628be68628b535")]
        case .sotho: [(file, "3e2e09e3b3ec7d3f7b945a8c2961890c7955725f8be502bc2315c0c0850984e6")]
        case .north: [(file, "f50f4229c989732105676d9b4288f0c05caf597db89fdea8c8cbddc57848060b")]
        case .omni:
            [
                ("vocabulary.json", "a3b21fec5981ad1da8f7155a78e369c2be93970ae628544e75ff2d2ecc6da21e"),
                (Self.modelDir + "/metadata.json", "7de3980e18e2b2cf8cbf515825848ece3df91784c5ee6f8704bee93cc50fae09"),
                (Self.modelDir + "/model.mil", "c044e76bdd0d6ecc1ff1a490852014178bbea73414f3e49885224561a252eafd"),
                (Self.modelDir + "/coremldata.bin", "34f048698645ad07bcb7f2a5dfb0ac15a6babed6a8afff3908a488b3da2bdd51"),
                (
                    Self.modelDir + "/analytics/coremldata.bin",
                    "4a08f9c42709bcace66aa6b6c8e8417934cccd3815f2cbdd6f06cc2b28f8ec43"
                ),
                (
                    Self.modelDir + "/weights/weight.bin",
                    "2be3670cd945b49e55306f0bd3fadc5898ea70f062e2b83696cf19600bef0f0a"
                ),
            ]
        }
    }
    func directory(in root: URL) -> URL { self == .omni ? root.appending(path: file) : root }
    func installed(in root: URL = Self.root) -> Bool {
        files.allSatisfy { FileManager.default.isReadableFile(atPath: directory(in: root).appending(path: $0.0).path) }
    }
    func verify(in root: URL) throws {
        for (name, expected) in files {
            let data = try Data(contentsOf: directory(in: root).appending(path: name), options: .mappedIfSafe)
            guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expected else {
                throw StudioError.pack
            }
        }
    }
    func install(in root: URL = Self.root) async throws {
        let fm = FileManager.default
        let stage = root.appending(path: UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        for (part, _) in files {
            try Task.checkCancellation()
            let url = URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(part)")!
            let destination = directory(in: stage).appending(path: part)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let (temp, response) = try await session.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw StudioError.pack }
            try fm.moveItem(at: temp, to: destination)
        }
        try verify(in: stage)
        try Task.checkCancellation()
        let destination = root.appending(path: file)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: stage.appending(path: file))
        } else {
            try fm.moveItem(at: stage.appending(path: file), to: destination)
        }
    }
}

@MainActor @Observable final class RegionalModels {
    var ready = Set(SpeechPack.allCases.filter { $0.installed() })
    var loading: SpeechPack?
    var failure: String?
    var download: Task<Void, Never>?
    func install(_ pack: SpeechPack) {
        guard loading == nil else { return }
        failure = nil
        loading = pack
        download = Task {
            defer {
                loading = nil
                download = nil
            }
            do {
                try await pack.install()
                ready.insert(pack)
            } catch {
                if !Task.isCancelled {
                    failure = "Couldn’t verify \(pack.title). Check your connection and disk space, then try again."
                }
            }
        }
    }
    func missing(_ code: String) -> Bool {
        guard let pack = SpeechPack.pack(code) else { return false }
        return !ready.contains(pack) || (pack != .omni && RegionalDecoder.cli == nil)
    }
}

/// Omni's CTC model identifies speech automatically. It has no forced-language token.
/// Specialist packs select a whole language family via their weights.
actor RegionalDecoder {
    static var cli: URL? {
        ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }.map { URL(fileURLWithPath: $0) }
    }
    let root: URL
    private var model: MLModel?
    private var tokens: [String] = []
    private var checked = Set<SpeechPack>()
    init(root: URL = SpeechPack.root) { self.root = root }

    func recognize(_ window: SpeechWindow, pack: SpeechPack) throws -> SpeechWindow.Decoded {
        if !checked.contains(pack) {
            try pack.verify(in: root)
            checked.insert(pack)
        }
        // Preserve the same seven-second bound for dictation and selected-text commands.
        var phrases = [String]()
        for start in stride(from: 0, to: window.samples.count, by: SpeechWindow.limit) {
            try Task.checkCancellation()
            let samples = Array(window.samples[start..<min(start + SpeechWindow.limit, window.samples.count)])
            let text = try pack == .omni ? multilingual(samples) : specialist(samples, pack: pack)
            if !text.isEmpty { phrases.append(text) }
        }
        return .init(text: phrases.joined(separator: " "), consumed: window.samples.count)
    }

    private func specialist(_ samples: [Float], pack: SpeechPack) throws -> String {
        guard let tool = Self.cli else { throw StudioError.pack }
        let task = Process()
        task.executableURL = tool
        // Stock whisper.cpp rejects the regional ISO codes. Use its default decoder
        // prefix with the fine-tuned weights and never enable --translate here.
        task.arguments = [
            "-m", root.appending(path: pack.file).path, "-t", "6", "-nt", "-np", "-otxt", "-of", "-", "-f", "-",
        ]
        let input = Pipe()
        let output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
        defer { timeout.cancel() }
        let pipe = input.fileHandleForWriting
        _ = fcntl(pipe.fileDescriptor, F_SETNOSIGPIPE, 1)
        do {
            try pipe.write(contentsOf: Self.wav(samples))
            try pipe.close()
        } catch {
            try? pipe.close()
            if task.isRunning { task.terminate() }
            throw StudioError.decode
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let phrase = String(data: data, encoding: .utf8) else {
            throw StudioError.decode
        }
        return phrase.trimmed
    }

    static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func word<T: FixedWidthInteger>(_ n: T) { withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: "RIFF".utf8)
        word(UInt32(samples.count * 2 + 36))
        data.append(contentsOf: "WAVEfmt ".utf8)
        word(UInt32(16))
        word(UInt16(1))
        word(UInt16(1))
        word(UInt32(SpeechWindow.rate))
        word(UInt32(SpeechWindow.rate * 2))
        word(UInt16(2))
        word(UInt16(16))
        data.append(contentsOf: "data".utf8)
        word(UInt32(samples.count * 2))
        let pcm = samples.map { Int16((max(-1, min(1, $0.isFinite ? $0 : 0)) * 32767).rounded()).littleEndian }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    private func multilingual(_ samples: [Float]) throws -> String {
        if model == nil {
            let base = SpeechPack.omni.directory(in: root)
            tokens = try JSONDecoder().decode(
                [String].self, from: Data(contentsOf: base.appending(path: "vocabulary.json")))
            let config = MLModelConfiguration()
            // The INT8 model can abort inside MPSGraph's MLIR compiler on Apple silicon.
            // CPU inference also leaves the GPU available to WhisperKit and the local assistant.
            config.computeUnits = .cpuOnly
            model = try MLModel(contentsOf: base.appending(path: SpeechPack.modelDir), configuration: config)
        }
        guard let model else { throw StudioError.pack }
        let n = 160_000
        let input = try MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .float16)
        let mean = samples.reduce(0, +) / Float(samples.count)
        var variance: Float = 0
        for sample in samples { variance += (sample - mean) * (sample - mean) }
        let scale = (variance / Float(samples.count) + Float(1e-5)).squareRoot()
        let audio = input.dataPointer.assumingMemoryBound(to: Float16.self)
        for i in 0..<n { audio[i] = i < samples.count ? Float16((samples[i] - mean) / scale) : 0 }
        let features = try MLDictionaryFeatureProvider(dictionary: ["audio": input])
        guard let logits = try model.prediction(from: features).featureValue(for: "logits")?.multiArrayValue,
            logits.dataType == .float16, logits.shape.last?.intValue == tokens.count,
            logits.strides.last?.intValue == 1, let stride = logits.strides.dropLast().last?.intValue
        else { throw StudioError.decode }
        let scores = logits.dataPointer.assumingMemoryBound(to: Float16.self)
        var previous = -1
        var text = ""
        for t in 0..<min(logits.count / tokens.count, (samples.count + 319) / 320) {
            let row = scores.advanced(by: t * stride)
            var best = 0
            for j in 1..<tokens.count where row[j] > row[best] { best = j }
            if best >= 4 && best != previous { text += tokens[best] }
            previous = best
        }
        return text.trimmed
    }
}
