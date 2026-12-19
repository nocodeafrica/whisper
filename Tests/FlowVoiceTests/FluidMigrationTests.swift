import XCTest
@testable import FlowVoice

final class FluidMigrationTests: XCTestCase {
    @MainActor func testOldPreferencesDoNotRouteNewRecordingsOrGetDeleted() throws {
        let domain = "FlowVoiceUpgrade." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("large-v3", forKey: "selectedModel")
        defaults.set("zu", forKey: "language")
        let state = AppState(settings: SettingsManager(defaults: defaults))
        XCTAssertEqual(state.language, "en")
        XCTAssertFalse(state.canRecord)
        state.isModelLoaded = true
        XCTAssertTrue(state.canRecord)
        XCTAssertEqual(defaults.string(forKey: "selectedModel"), "large-v3")
        XCTAssertEqual(defaults.string(forKey: "language"), "zu")
    }

    func testLegacyRecordingRemainsReadableAndOnlyEnglishCanResume() throws {
        for model in ["base", "small", "medium", "large-v3"] {
            for language in ["en", "auto", "zu"] {
                let old: [String: Any] = [
                    "id": UUID().uuidString, "date": 0.0, "model": model, "language": language,
                    "parts": [["end": 16000, "text": "Saved", "continuous": false]],
                ]
                let draft = try JSONDecoder().decode(
                    TranscriptDraft.self, from: JSONSerialization.data(withJSONObject: old))
                XCTAssertEqual(draft.text, "Saved")
                XCTAssertEqual(draft.model.rawValue, model)
                XCTAssertEqual(draft.canResumeWithFluid, language != "zu")
            }
        }
    }

    func testMissingModelAndWrongLanguageFailExplicitly() async throws {
        let engine = TranscriptionEngine(modelDirectory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        do {
            try await engine.loadModel()
            XCTFail("Should fail for a missing model")
        } catch SpeechFailure.missingAssets {}
        do {
            _ = try await engine.transcribe(audioSamples: [1], language: "zu")
            XCTFail("Must not silently transcribe unsupported audio as English")
        } catch SpeechFailure.unsupportedLanguage {}
    }

    func testSubwordsAtContinuousCutStayTogether() {
        var words = FluidWords()
        words.append("▁Hello", frame: 0)
        words.append("▁build", frame: 35)
        words.append("ings", frame: 37)
        words.append(".", frame: 38)
        words.append("<blank>", frame: 40)
        words.append("▁Next", frame: 55)
        words.append("▁phrase", frame: 85)
        XCTAssertEqual(words.text, "Hello buildings. Next phrase")
        let window = SpeechWindow([Float](repeating: 0.1, count: SpeechWindow.limit), continuous: true)
        let cut = window.aligned(text: words.text, words: words.timings)
        XCTAssertEqual(cut.text, "Hello buildings.")
        XCTAssertEqual(cut.consumed, 54 * 1280)
    }

    func testVoiceEditBeyondOneModelWindow() async throws {
        let directory = try PublicSpeechFixture.directory()
        let source = try PublicSpeechFixture.samples(in: directory, named: "eng-0127")
        let phrase = source + [Float](repeating: 0, count: max(0, 3 * SpeechWindow.rate - source.count))
        let engine = TranscriptionEngine()
        try await engine.loadModel()
        let text = try await engine.transcribe(audioSamples: Array(repeating: phrase, count: 7).flatMap { $0 })
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter })
        XCTAssertEqual(words.filter { $0 == "listed" }.count, 7, text)
        XCTAssertEqual(words.filter { $0 == "borders" }.count, 7, text)
    }
}
