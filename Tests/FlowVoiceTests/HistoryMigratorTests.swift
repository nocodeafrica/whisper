import XCTest
@testable import FlowVoice

// The store-write half of migration (insert + key removal) is verified in the
// running app; a live ModelContainer crashes on teardown under `swift test`.
// The risky part, decoding the legacy blob, is pure and unit-tested here.
final class HistoryMigratorTests: XCTestCase {
    private struct LegacyRecord: Codable {
        let id: UUID
        let text: String
        let date: Date
        let duration: TimeInterval
        let wasEnhanced: Bool
        let status: String
    }

    func test_decodeLegacy_parsesValidBlob() throws {
        let legacy = [
            LegacyRecord(id: UUID(), text: "one", date: Date(timeIntervalSince1970: 10), duration: 1, wasEnhanced: false, status: "success"),
            LegacyRecord(id: UUID(), text: "two", date: Date(timeIntervalSince1970: 20), duration: 2, wasEnhanced: true, status: "failed")
        ]
        let data = try JSONEncoder().encode(legacy)

        let decoded = HistoryMigrator.decodeLegacy(data)

        XCTAssertEqual(decoded?.count, 2)
        XCTAssertEqual(decoded?.map(\.text), ["one", "two"])
        XCTAssertEqual(decoded?[1].status, "failed")
        XCTAssertEqual(decoded?[1].wasEnhanced, true)
    }

    func test_decodeLegacy_emptyArray_returnsEmpty() throws {
        let data = try JSONEncoder().encode([LegacyRecord]())
        XCTAssertEqual(HistoryMigrator.decodeLegacy(data)?.count, 0)
    }

    func test_decodeLegacy_corruptBlob_returnsNil() {
        let data = Data([0x00, 0x01, 0x02])
        XCTAssertNil(HistoryMigrator.decodeLegacy(data))
    }

    func test_legacyKey_matchesOldUserDefaultsKey() {
        XCTAssertEqual(HistoryMigrator.legacyKey, "FlowVoice_TranscriptionHistory")
    }
}
