import XCTest
@testable import FlowVoice

final class TranscriptionRecordTests: XCTestCase {
    func test_status_roundTripsThroughRawValue() {
        let record = TranscriptionRecord(text: "hello", status: .failed)
        XCTAssertEqual(record.statusRaw, "failed")
        XCTAssertEqual(record.status, .failed)
        record.status = .success
        XCTAssertEqual(record.statusRaw, "success")
    }

    func test_defaults_areSet() {
        let record = TranscriptionRecord(text: "hi")
        XCTAssertFalse(record.isPinned)
        XCTAssertFalse(record.wasEnhanced)
        XCTAssertNil(record.appName)
        XCTAssertEqual(record.status, .success)
    }
}

// Note: HistoryStore's SwiftData CRUD/search are verified in the running app
// (a live ModelContainer crashes on teardown under the SwiftPM `swift test`
// host). The non-trivial ordering logic is pure and unit-tested here.
final class HistoryOrderingTests: XCTestCase {
    private func record(_ text: String, date: TimeInterval, pinned: Bool = false) -> TranscriptionRecord {
        let r = TranscriptionRecord(text: text, date: Date(timeIntervalSince1970: date))
        r.isPinned = pinned
        return r
    }

    func test_sortedPinnedThenNewest_pinnedFirst_thenByDateDesc() {
        let input = [
            record("old", date: 100),
            record("new", date: 200),
            record("pinned old", date: 50, pinned: true)
        ]
        let sorted = HistoryStore.sortedPinnedThenNewest(input)
        XCTAssertEqual(sorted.map(\.text), ["pinned old", "new", "old"])
    }

    func test_sortedPinnedThenNewest_multiplePinned_orderedByDate() {
        let input = [
            record("pin A", date: 10, pinned: true),
            record("plain", date: 300),
            record("pin B", date: 20, pinned: true)
        ]
        let sorted = HistoryStore.sortedPinnedThenNewest(input)
        XCTAssertEqual(sorted.map(\.text), ["pin B", "pin A", "plain"])
    }

    func test_recentSlice_limitsAndOrdersNewestFirst() {
        let input = (0..<8).map { record("note \($0)", date: TimeInterval($0)) }
        let recent = HistoryStore.recentSlice(input, limit: 5)
        XCTAssertEqual(recent.count, 5)
        XCTAssertEqual(recent.first?.text, "note 7")
        XCTAssertEqual(recent.last?.text, "note 3")
    }

    func test_recentSlice_limitLargerThanCount_returnsAll() {
        let input = [record("a", date: 1), record("b", date: 2)]
        XCTAssertEqual(HistoryStore.recentSlice(input, limit: 5).count, 2)
    }
}
