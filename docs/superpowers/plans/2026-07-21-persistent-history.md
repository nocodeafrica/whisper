# Persistent Searchable History Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace FlowVoice's 20-item UserDefaults dictation history with an unlimited, searchable, reusable SwiftData store surfaced through a dedicated History window.

**Architecture:** A SwiftData `@Model` record type persisted in Application Support via a `ModelContainer` created at launch. A `HistoryStore` wraps `ModelContext` with add/fetch/search/mutate operations. A one-time `HistoryMigrator` imports the legacy UserDefaults blob. `AppState` and `AppDelegate` route dictation results into the store; a new AppDelegate-managed `NSWindow` hosts a SwiftUI `HistoryView` with live `@Query` search and per-row re-insert/copy/edit/pin/delete.

**Tech Stack:** Swift 5.9, macOS 14, SwiftUI, SwiftData, AppKit (`NSWindow`/`NSHostingController`), Observation (`@Observable`), WhisperKit (existing, untouched).

## Global Constraints

- Deployment target: macOS 14.0 (SwiftData + Observation available). Copied from `Package.swift` / `project.yml`.
- No new external dependencies. SwiftData is a system framework.
- No em-dashes in any user-facing string or copy. Use comma, colon, or separate sentences.
- Menu-bar-only app: no main window scene. All windows are AppDelegate-managed `NSWindow` created like `openSettings()` (`AppDelegate.swift:731`).
- `AppState` is `@MainActor @Observable`. `TextInserter`, `ContextDetector`, `HistoryStore` calls happen on the main actor.
- Store new source files under `Sources/FlowVoice/Storage/` and `Sources/FlowVoice/Views/`, matching existing layout.
- Preserve existing dictation flow: history writes must never crash or block insertion (`AppDelegate.swift:523`, `:542`).

---

## File Structure

- Create `Sources/FlowVoice/Storage/TranscriptionRecord.swift` — SwiftData `@Model` record + `TranscriptionStatus` enum (moved out of `AppState.swift`).
- Create `Sources/FlowVoice/Storage/HistoryStore.swift` — `ModelContext` wrapper: add, fetchRecent, fetchAll, search, delete, clearAll, togglePin, updateText.
- Create `Sources/FlowVoice/Storage/HistoryMigrator.swift` — one-time legacy UserDefaults import.
- Create `Sources/FlowVoice/Views/HistoryView.swift` — dedicated window UI: search field, filter, list, empty/no-results states.
- Create `Sources/FlowVoice/Views/HistoryRow.swift` — one row: text, meta, actions (re-insert, copy, edit, pin, delete).
- Modify `Sources/FlowVoice/App/AppState.swift` — remove struct record + 20-cap + JSON save/load; hold `HistoryStore`; expose `recentHistory`.
- Modify `Sources/FlowVoice/App/AppDelegate.swift` — build `ModelContainer`, run migrator, inject store into `AppState`, add `openHistory()`.
- Modify `Sources/FlowVoice/Views/MenuBarView.swift` — recent-5 preview + "Open History" button (replaces full scroll list).
- Modify `Sources/FlowVoice/Views/DockWidget.swift` — total-count badge from store; expand opens History window.
- Create `Tests/FlowVoiceTests/HistoryStoreTests.swift` and `Tests/FlowVoiceTests/HistoryMigratorTests.swift` — in-memory SwiftData unit tests.
- Modify `Package.swift` — add `FlowVoiceTests` test target.

---

## Task 1: SwiftData record model + test target

**Files:**
- Create: `Sources/FlowVoice/Storage/TranscriptionRecord.swift`
- Modify: `Sources/FlowVoice/App/AppState.swift` (remove old `struct TranscriptionRecord` + `enum TranscriptionStatus`, lines 12-35)
- Modify: `Package.swift` (add test target)
- Test: `Tests/FlowVoiceTests/HistoryStoreTests.swift` (model portion)

**Interfaces:**
- Produces:
  - `enum TranscriptionStatus: String, Codable { case success, failed }`
  - `@Model final class TranscriptionRecord` with stored `id: UUID`, `text: String`, `date: Date`, `duration: TimeInterval`, `wasEnhanced: Bool`, `statusRaw: String`, `isPinned: Bool`, `appName: String?`; computed `var status: TranscriptionStatus`; `init(text:date:duration:wasEnhanced:status:isPinned:appName:)`.

- [ ] **Step 1: Add the test target to Package.swift**

In `Package.swift`, add after the `.executableTarget(...)` block (inside `targets: [...]`):

```swift
        .testTarget(
            name: "FlowVoiceTests",
            dependencies: ["FlowVoice"],
            path: "Tests/FlowVoiceTests"
        )
```

- [ ] **Step 2: Write the failing test**

Create `Tests/FlowVoiceTests/HistoryStoreTests.swift`:

```swift
import XCTest
import SwiftData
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
```

- [ ] **Step 3: Run test to verify it fails**

Run: `swift test --filter TranscriptionRecordTests`
Expected: FAIL to compile ("cannot find 'TranscriptionRecord' in scope" / type is a struct without `statusRaw`).

- [ ] **Step 4: Create the model**

Create `Sources/FlowVoice/Storage/TranscriptionRecord.swift`:

```swift
import Foundation
import SwiftData

enum TranscriptionStatus: String, Codable {
    case success
    case failed
}

@Model
final class TranscriptionRecord {
    @Attribute(.unique) var id: UUID
    var text: String
    var date: Date
    var duration: TimeInterval
    var wasEnhanced: Bool
    var statusRaw: String
    var isPinned: Bool
    var appName: String?

    init(
        text: String,
        date: Date = Date(),
        duration: TimeInterval = 0,
        wasEnhanced: Bool = false,
        status: TranscriptionStatus = .success,
        isPinned: Bool = false,
        appName: String? = nil
    ) {
        self.id = UUID()
        self.text = text
        self.date = date
        self.duration = duration
        self.wasEnhanced = wasEnhanced
        self.statusRaw = status.rawValue
        self.isPinned = isPinned
        self.appName = appName
    }

    var status: TranscriptionStatus {
        get { TranscriptionStatus(rawValue: statusRaw) ?? .success }
        set { statusRaw = newValue.rawValue }
    }
}
```

- [ ] **Step 5: Remove the old struct + enum from AppState.swift**

In `Sources/FlowVoice/App/AppState.swift`, delete lines 12-35 (the `// MARK: - Transcription History` block: `enum TranscriptionStatus` and `struct TranscriptionRecord`). Leave the rest of the file for now; it will not compile yet (fixed in Task 4). Do NOT run the full app build in this task.

- [ ] **Step 6: Run test to verify it passes**

Run: `swift test --filter TranscriptionRecordTests`
Expected: PASS (2 tests). Note: `AppState.swift` referencing the removed struct is acceptable here only if the test target compiles the model file; if `swift test` fails to build the whole module because of `AppState.swift`, proceed to Task 4 wiring in the SAME working session before committing, then run this test. If the module compiles (AppState only references types now provided by the new file), tests pass immediately.

> Implementation note: `swift test` compiles the entire `FlowVoice` module. If `AppState.swift` still references removed members, Task 1 and Task 4 must land together before a green test run. Sequence Task 4 immediately after Task 1 and commit once both are green. Tasks 2 and 3 can then be layered on.

- [ ] **Step 7: Commit (after Task 4 is also green — see note)**

```bash
git add Package.swift Sources/FlowVoice/Storage/TranscriptionRecord.swift Sources/FlowVoice/App/AppState.swift
git commit -m "feat: add SwiftData TranscriptionRecord model and test target"
```

---

## Task 2: HistoryStore

**Files:**
- Create: `Sources/FlowVoice/Storage/HistoryStore.swift`
- Test: `Tests/FlowVoiceTests/HistoryStoreTests.swift` (append)

**Interfaces:**
- Consumes: `TranscriptionRecord`, `TranscriptionStatus` (Task 1).
- Produces:
  - `@MainActor final class HistoryStore`
  - `init(context: ModelContext)`
  - `func add(text: String, duration: TimeInterval, wasEnhanced: Bool, status: TranscriptionStatus, appName: String?) -> TranscriptionRecord`
  - `func fetchRecent(limit: Int) -> [TranscriptionRecord]`
  - `func fetchAll() -> [TranscriptionRecord]`
  - `func search(_ query: String) -> [TranscriptionRecord]`
  - `func totalCount() -> Int`
  - `func delete(_ record: TranscriptionRecord)`
  - `func clearAll()`
  - `func togglePin(_ record: TranscriptionRecord)`
  - `func updateText(_ record: TranscriptionRecord, to newText: String)`

- [ ] **Step 1: Write the failing tests**

Append to `Tests/FlowVoiceTests/HistoryStoreTests.swift`:

```swift
final class HistoryStoreTests: XCTestCase {
    @MainActor
    private func makeStore() throws -> HistoryStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TranscriptionRecord.self, configurations: config)
        return HistoryStore(context: container.mainContext)
    }

    @MainActor
    func test_add_thenFetchAll_returnsRecord() throws {
        let store = try makeStore()
        _ = store.add(text: "first note", duration: 1, wasEnhanced: false, status: .success, appName: "Notes")
        let all = store.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.text, "first note")
        XCTAssertEqual(all.first?.appName, "Notes")
    }

    @MainActor
    func test_fetchAll_isSortedNewestFirst_pinnedSurfaced() throws {
        let store = try makeStore()
        let old = store.add(text: "old", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        old.date = Date(timeIntervalSince1970: 100)
        let new = store.add(text: "new", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        new.date = Date(timeIntervalSince1970: 200)
        let pinnedOld = store.add(text: "pinned old", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        pinnedOld.date = Date(timeIntervalSince1970: 50)
        store.togglePin(pinnedOld)
        let all = store.fetchAll()
        XCTAssertEqual(all.map(\.text), ["pinned old", "new", "old"])
    }

    @MainActor
    func test_fetchRecent_limitsCount() throws {
        let store = try makeStore()
        for i in 0..<8 {
            let r = store.add(text: "note \(i)", duration: 0, wasEnhanced: false, status: .success, appName: nil)
            r.date = Date(timeIntervalSince1970: TimeInterval(i))
        }
        XCTAssertEqual(store.fetchRecent(limit: 5).count, 5)
        XCTAssertEqual(store.fetchRecent(limit: 5).first?.text, "note 7")
    }

    @MainActor
    func test_search_isCaseAndDiacriticInsensitive() throws {
        let store = try makeStore()
        _ = store.add(text: "Café meeting notes", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        _ = store.add(text: "grocery list", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        XCTAssertEqual(store.search("cafe").map(\.text), ["Café meeting notes"])
        XCTAssertEqual(store.search("").count, 2)
    }

    @MainActor
    func test_delete_removesSingleRecord() throws {
        let store = try makeStore()
        let a = store.add(text: "a", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        _ = store.add(text: "b", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        store.delete(a)
        XCTAssertEqual(store.fetchAll().map(\.text), ["b"])
    }

    @MainActor
    func test_clearAll_emptiesStore() throws {
        let store = try makeStore()
        _ = store.add(text: "a", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        _ = store.add(text: "b", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        store.clearAll()
        XCTAssertEqual(store.totalCount(), 0)
    }

    @MainActor
    func test_updateText_persists() throws {
        let store = try makeStore()
        let r = store.add(text: "typo", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        store.updateText(r, to: "fixed")
        XCTAssertEqual(store.fetchAll().first?.text, "fixed")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter HistoryStoreTests`
Expected: FAIL to compile ("cannot find 'HistoryStore' in scope").

- [ ] **Step 3: Implement HistoryStore**

Create `Sources/FlowVoice/Storage/HistoryStore.swift`:

```swift
import Foundation
import SwiftData

@MainActor
final class HistoryStore {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    @discardableResult
    func add(
        text: String,
        duration: TimeInterval,
        wasEnhanced: Bool,
        status: TranscriptionStatus,
        appName: String?
    ) -> TranscriptionRecord {
        let record = TranscriptionRecord(
            text: text,
            duration: duration,
            wasEnhanced: wasEnhanced,
            status: status,
            appName: appName
        )
        context.insert(record)
        save()
        return record
    }

    func fetchAll() -> [TranscriptionRecord] {
        let descriptor = FetchDescriptor<TranscriptionRecord>(
            sortBy: [
                SortDescriptor(\.isPinned, order: .reverse),
                SortDescriptor(\.date, order: .reverse)
            ]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchRecent(limit: Int) -> [TranscriptionRecord] {
        var descriptor = FetchDescriptor<TranscriptionRecord>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor)) ?? []
    }

    func search(_ query: String) -> [TranscriptionRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fetchAll() }
        let predicate = #Predicate<TranscriptionRecord> { $0.text.localizedStandardContains(trimmed) }
        let descriptor = FetchDescriptor<TranscriptionRecord>(
            predicate: predicate,
            sortBy: [
                SortDescriptor(\.isPinned, order: .reverse),
                SortDescriptor(\.date, order: .reverse)
            ]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func totalCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<TranscriptionRecord>())) ?? 0
    }

    func delete(_ record: TranscriptionRecord) {
        context.delete(record)
        save()
    }

    func clearAll() {
        try? context.delete(model: TranscriptionRecord.self)
        save()
    }

    func togglePin(_ record: TranscriptionRecord) {
        record.isPinned.toggle()
        save()
    }

    func updateText(_ record: TranscriptionRecord, to newText: String) {
        record.text = newText
        save()
    }

    private func save() {
        do {
            try context.save()
        } catch {
            NSLog("[FlowVoice] HistoryStore save failed: \(error.localizedDescription)")
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter HistoryStoreTests`
Expected: PASS (7 tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/FlowVoice/Storage/HistoryStore.swift Tests/FlowVoiceTests/HistoryStoreTests.swift
git commit -m "feat: add HistoryStore with search, pin, and CRUD over SwiftData"
```

---

## Task 3: Legacy migration

**Files:**
- Create: `Sources/FlowVoice/Storage/HistoryMigrator.swift`
- Test: `Tests/FlowVoiceTests/HistoryMigratorTests.swift`

**Interfaces:**
- Consumes: `HistoryStore`, `TranscriptionRecord`, `TranscriptionStatus`.
- Produces:
  - `@MainActor enum HistoryMigrator`
  - `static let legacyKey = "FlowVoice_TranscriptionHistory"`
  - `static func migrateIfNeeded(store: HistoryStore, defaults: UserDefaults)` — imports legacy JSON blob when the store is empty and the key exists, then removes the key.

Legacy blob shape (the old `Codable` struct): `[{ "id": UUID, "text": String, "date": Date, "duration": Double, "wasEnhanced": Bool, "status": "success"|"failed" }]`, encoded with `JSONEncoder` default strategies (Date as `Double` reference-date).

- [ ] **Step 1: Write the failing tests**

Create `Tests/FlowVoiceTests/HistoryMigratorTests.swift`:

```swift
import XCTest
import SwiftData
@testable import FlowVoice

final class HistoryMigratorTests: XCTestCase {
    private struct LegacyRecord: Codable {
        let id: UUID
        let text: String
        let date: Date
        let duration: TimeInterval
        let wasEnhanced: Bool
        let status: String
    }

    @MainActor
    private func makeStore() throws -> HistoryStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TranscriptionRecord.self, configurations: config)
        return HistoryStore(context: container.mainContext)
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @MainActor
    func test_migrate_importsLegacyBlob_andRemovesKey() throws {
        let store = try makeStore()
        let defaults = makeDefaults()
        let legacy = [
            LegacyRecord(id: UUID(), text: "one", date: Date(timeIntervalSince1970: 10), duration: 1, wasEnhanced: false, status: "success"),
            LegacyRecord(id: UUID(), text: "two", date: Date(timeIntervalSince1970: 20), duration: 2, wasEnhanced: true, status: "failed")
        ]
        defaults.set(try JSONEncoder().encode(legacy), forKey: HistoryMigrator.legacyKey)

        HistoryMigrator.migrateIfNeeded(store: store, defaults: defaults)

        XCTAssertEqual(store.totalCount(), 2)
        XCTAssertNil(defaults.data(forKey: HistoryMigrator.legacyKey))
        let texts = Set(store.fetchAll().map(\.text))
        XCTAssertEqual(texts, ["one", "two"])
    }

    @MainActor
    func test_migrate_isIdempotent_noDuplicatesOnSecondRun() throws {
        let store = try makeStore()
        let defaults = makeDefaults()
        let legacy = [LegacyRecord(id: UUID(), text: "one", date: Date(), duration: 0, wasEnhanced: false, status: "success")]
        defaults.set(try JSONEncoder().encode(legacy), forKey: HistoryMigrator.legacyKey)

        HistoryMigrator.migrateIfNeeded(store: store, defaults: defaults)
        HistoryMigrator.migrateIfNeeded(store: store, defaults: defaults)

        XCTAssertEqual(store.totalCount(), 1)
    }

    @MainActor
    func test_migrate_skipsWhenStoreNotEmpty() throws {
        let store = try makeStore()
        let defaults = makeDefaults()
        _ = store.add(text: "existing", duration: 0, wasEnhanced: false, status: .success, appName: nil)
        let legacy = [LegacyRecord(id: UUID(), text: "legacy", date: Date(), duration: 0, wasEnhanced: false, status: "success")]
        defaults.set(try JSONEncoder().encode(legacy), forKey: HistoryMigrator.legacyKey)

        HistoryMigrator.migrateIfNeeded(store: store, defaults: defaults)

        XCTAssertEqual(store.totalCount(), 1)
        XCTAssertEqual(store.fetchAll().first?.text, "existing")
    }

    @MainActor
    func test_migrate_corruptBlob_leavesKeyAndDoesNotCrash() throws {
        let store = try makeStore()
        let defaults = makeDefaults()
        defaults.set(Data([0x00, 0x01, 0x02]), forKey: HistoryMigrator.legacyKey)

        HistoryMigrator.migrateIfNeeded(store: store, defaults: defaults)

        XCTAssertEqual(store.totalCount(), 0)
        XCTAssertNotNil(defaults.data(forKey: HistoryMigrator.legacyKey))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter HistoryMigratorTests`
Expected: FAIL to compile ("cannot find 'HistoryMigrator' in scope").

- [ ] **Step 3: Implement HistoryMigrator**

Create `Sources/FlowVoice/Storage/HistoryMigrator.swift`:

```swift
import Foundation

@MainActor
enum HistoryMigrator {
    static let legacyKey = "FlowVoice_TranscriptionHistory"

    private struct LegacyRecord: Codable {
        let id: UUID
        let text: String
        let date: Date
        let duration: TimeInterval
        let wasEnhanced: Bool
        let status: String
    }

    static func migrateIfNeeded(store: HistoryStore, defaults: UserDefaults = .standard) {
        guard store.totalCount() == 0 else { return }
        guard let data = defaults.data(forKey: legacyKey) else { return }

        let legacy: [LegacyRecord]
        do {
            legacy = try JSONDecoder().decode([LegacyRecord].self, from: data)
        } catch {
            NSLog("[FlowVoice] History migration decode failed, leaving legacy data intact: \(error.localizedDescription)")
            return
        }

        for item in legacy {
            let status = TranscriptionStatus(rawValue: item.status) ?? .success
            store.add(
                text: item.text,
                duration: item.duration,
                wasEnhanced: item.wasEnhanced,
                status: status,
                appName: nil
            )
        }
        defaults.removeObject(forKey: legacyKey)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter HistoryMigratorTests`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/FlowVoice/Storage/HistoryMigrator.swift Tests/FlowVoiceTests/HistoryMigratorTests.swift
git commit -m "feat: add one-time legacy history migration into SwiftData"
```

---

## Task 4: Wire AppState + AppDelegate to the store

**Files:**
- Modify: `Sources/FlowVoice/App/AppState.swift`
- Modify: `Sources/FlowVoice/App/AppDelegate.swift`

**Interfaces:**
- Consumes: `HistoryStore`, `HistoryMigrator`, `ContextDetector` (`detectCurrentApp() -> AppContext { name, bundleID, category }`), `TranscriptionRecord`.
- Produces (on `AppState`):
  - `var historyStore: HistoryStore?`
  - `var recentHistory: [TranscriptionRecord]` (computed, last 5; empty if no store)
  - `var historyCount: Int` (computed; 0 if no store)
  - `func attachStore(_ store: HistoryStore)`
  - `func addToHistory(_ text: String, wasEnhanced: Bool, status: TranscriptionStatus, appName: String?)`
  - `func clearHistory()`

- [ ] **Step 1: Rewrite the history section of AppState.swift**

In `Sources/FlowVoice/App/AppState.swift`, replace the current history members and methods (`transcriptionHistory`, `historyKey`, `maxHistory`, `addToHistory`, `clearHistory`, `saveHistory`, `loadHistory`, and the `loadHistory()` call in `init`) with:

```swift
    // Persistent history (SwiftData-backed via HistoryStore)
    var historyStore: HistoryStore?
    var recordingStartTime: Date?

    var recentHistory: [TranscriptionRecord] {
        historyStore?.fetchRecent(limit: 5) ?? []
    }

    var historyCount: Int {
        historyStore?.totalCount() ?? 0
    }

    func attachStore(_ store: HistoryStore) {
        historyStore = store
    }

    func addToHistory(_ text: String, wasEnhanced: Bool = false, status: TranscriptionStatus = .success, appName: String? = nil) {
        let duration = recordingStartTime.map { Date().timeIntervalSince($0) } ?? 0
        historyStore?.add(text: text, duration: duration, wasEnhanced: wasEnhanced, status: status, appName: appName)
    }

    func clearHistory() {
        historyStore?.clearAll()
    }
```

Update `init()` to remove `loadHistory()` (store is attached later by AppDelegate):

```swift
    init() {}
```

Leave `reset()` unchanged (it already nils `recordingStartTime`).

- [ ] **Step 2: Create the container + migrate + attach in AppDelegate**

In `Sources/FlowVoice/App/AppDelegate.swift`, add a stored property near `let appState = AppState()` (line 32):

```swift
    private var modelContainer: ModelContainer?
    private var historyWindow: NSWindow?
```

Add `import SwiftData` at the top of the file (with the other imports).

In `applicationDidFinishLaunching` (find the method; it is where `appState`, hotkeys, and menu bar are set up), add near the start, before any dictation can occur:

```swift
        do {
            let container = try ModelContainer(for: TranscriptionRecord.self)
            self.modelContainer = container
            let store = HistoryStore(context: container.mainContext)
            HistoryMigrator.migrateIfNeeded(store: store)
            appState.attachStore(store)
        } catch {
            NSLog("[FlowVoice] Failed to init history store: \(error.localizedDescription)")
        }
```

- [ ] **Step 3: Populate appName at the dictation call sites**

At `AppDelegate.swift:523`, change:

```swift
            appState.addToHistory(finalText, wasEnhanced: wasEnhanced)
```

to:

```swift
            let insertedApp = contextDetector.detectCurrentApp().name
            appState.addToHistory(finalText, wasEnhanced: wasEnhanced, appName: insertedApp)
```

If `AppDelegate` does not already hold a `ContextDetector`, add `private let contextDetector = ContextDetector()` near line 32. (Check first with a grep; reuse the existing instance if present.)

At `AppDelegate.swift:542`, leave the failed-status call but add explicit args:

```swift
                appState.addToHistory(partial, status: .failed, appName: nil)
```

- [ ] **Step 4: Build the app**

Run: `swift build`
Expected: Build succeeds. If `MenuBarView.swift` / `DockWidget.swift` reference `appState.transcriptionHistory`, they will fail here. That is expected. Fix minimally in this step by replacing `appState.transcriptionHistory` reads with `appState.recentHistory` and `appState.transcriptionHistory.count` with `appState.historyCount`, and `appState.transcriptionHistory.isEmpty` with `appState.recentHistory.isEmpty`, so the module compiles. Full UI redesign of these views happens in Task 6.

- [ ] **Step 5: Run the full test suite**

Run: `swift test`
Expected: PASS (all 13 tests from Tasks 1-3). This confirms the model + store + migrator still compile and pass with AppState rewired.

- [ ] **Step 6: Commit**

```bash
git add Sources/FlowVoice/App/AppState.swift Sources/FlowVoice/App/AppDelegate.swift Sources/FlowVoice/Views/MenuBarView.swift Sources/FlowVoice/Views/DockWidget.swift
git commit -m "feat: back AppState history with SwiftData store and run migration at launch"
```

---

## Task 5: History window UI

**Files:**
- Create: `Sources/FlowVoice/Views/HistoryView.swift`
- Create: `Sources/FlowVoice/Views/HistoryRow.swift`

**Interfaces:**
- Consumes: `TranscriptionRecord`, `HistoryStore`, `TextInserter` (`insertText(_ text: String)`).
- Produces:
  - `struct HistoryView: View` with `init(store: HistoryStore, onReinsert: @escaping (String) -> Void)`
  - `struct HistoryRow: View` with `init(record: TranscriptionRecord, onReinsert: @escaping () -> Void, onCopy: @escaping () -> Void, onPin: @escaping () -> Void, onDelete: @escaping () -> Void, onEditCommit: @escaping (String) -> Void)`

Uses local `@State` results refreshed from `store` on search change and after mutations (SwiftData `@Query` needs a `modelContainer` in the environment; since this window is AppKit-hosted and the store is passed explicitly, drive the list from `store` fetches held in `@State` and refresh after each action for simplicity and testability).

- [ ] **Step 1: Create HistoryRow.swift**

```swift
import SwiftUI

struct HistoryRow: View {
    let record: TranscriptionRecord
    let onReinsert: () -> Void
    let onCopy: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    let onEditCommit: (String) -> Void

    @State private var isEditing = false
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isEditing {
                TextField("Edit text", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...6)
                    .onSubmit { commit() }
                HStack {
                    Button("Save") { commit() }
                    Button("Cancel") { isEditing = false }
                }
                .font(.caption)
            } else {
                Text(record.text)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }

            HStack(spacing: 10) {
                Text(record.date, style: .date)
                Text(record.date, style: .time)
                if record.duration > 0 {
                    Text("\(Int(record.duration))s")
                }
                if let app = record.appName, !app.isEmpty {
                    Text(app)
                }
                if record.wasEnhanced {
                    Image(systemName: "sparkles")
                }
                if record.status == .failed {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Spacer()
                Button(action: onReinsert) { Image(systemName: "arrow.uturn.left") }
                    .help("Insert into current app")
                Button(action: onCopy) { Image(systemName: "doc.on.doc") }
                    .help("Copy")
                Button { draft = record.text; isEditing = true } label: { Image(systemName: "pencil") }
                    .help("Edit")
                Button(action: onPin) { Image(systemName: record.isPinned ? "pin.fill" : "pin") }
                    .help(record.isPinned ? "Unpin" : "Pin")
                Button(action: onDelete) { Image(systemName: "trash") }
                    .help("Delete")
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { onEditCommit(trimmed) }
        isEditing = false
    }
}
```

- [ ] **Step 2: Create HistoryView.swift**

```swift
import SwiftUI
import AppKit

struct HistoryView: View {
    let store: HistoryStore
    let onReinsert: (String) -> Void

    @State private var query = ""
    @State private var showPinnedOnly = false
    @State private var records: [TranscriptionRecord] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search history", text: $query)
                    .textFieldStyle(.plain)
                    .onChange(of: query) { _, _ in refresh() }
                Picker("", selection: $showPinnedOnly) {
                    Text("All").tag(false)
                    Text("Pinned").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: showPinnedOnly) { _, _ in refresh() }
            }
            .padding(10)
            Divider()

            if records.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(records) { record in
                        HistoryRow(
                            record: record,
                            onReinsert: { onReinsert(record.text) },
                            onCopy: { copy(record.text) },
                            onPin: { store.togglePin(record); refresh() },
                            onDelete: { store.delete(record); refresh() },
                            onEditCommit: { store.updateText(record, to: $0); refresh() }
                        )
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 460, minHeight: 420)
        .onAppear { refresh() }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: query.isEmpty ? "clock" : "magnifyingglass")
                .font(.largeTitle).foregroundStyle(.tertiary)
            Text(query.isEmpty ? "No dictations yet" : "No matches for \"\(query)\"")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func refresh() {
        var result = store.search(query)
        if showPinnedOnly { result = result.filter(\.isPinned) }
        records = result
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
```

- [ ] **Step 3: Build**

Run: `swift build`
Expected: Build succeeds. (No unit test: SwiftUI views are verified by build + manual run in Task 6.)

- [ ] **Step 4: Commit**

```bash
git add Sources/FlowVoice/Views/HistoryView.swift Sources/FlowVoice/Views/HistoryRow.swift
git commit -m "feat: add dedicated History window UI with search, edit, pin, re-insert"
```

---

## Task 6: Open the window + menu bar / dock hooks

**Files:**
- Modify: `Sources/FlowVoice/App/AppDelegate.swift`
- Modify: `Sources/FlowVoice/Views/MenuBarView.swift`
- Modify: `Sources/FlowVoice/Views/DockWidget.swift`

**Interfaces:**
- Consumes: `HistoryView`, `appState.recentHistory`, `appState.historyCount`, existing `textInserter` (find its property name in AppDelegate; it inserts via `insertText(_:)`).
- Produces: `AppDelegate.openHistory()`; a `onOpenHistory` closure passed into `MenuBarView` and `DockWidget`.

- [ ] **Step 1: Add openHistory() to AppDelegate**

In `Sources/FlowVoice/App/AppDelegate.swift`, add (modeled on `openSettings()` at line 731):

```swift
    func openHistory() {
        if let window = historyWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard let store = appState.historyStore else { return }

        let view = HistoryView(store: store) { [weak self] text in
            self?.reinsertFromHistory(text)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "FlowVoice History"
        window.contentViewController = NSHostingController(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.historyWindow = window
    }

    private func reinsertFromHistory(_ text: String) {
        // Re-insert into whatever app is now frontmost. Mirror the normal insertion path.
        textInserter.insertText(text)
    }
```

Confirm the `TextInserter` property name (grep `TextInserter(` / `textInserter` in AppDelegate) and use it in `reinsertFromHistory`. If none exists, add `private let textInserter = TextInserter()` near line 32.

- [ ] **Step 2: Redesign the MenuBarView history section**

In `Sources/FlowVoice/Views/MenuBarView.swift`, replace the history block (around lines 129-159, the `if !appState.transcriptionHistory.isEmpty { ... ForEach(appState.transcriptionHistory) ... }` and its clear button) with a recent-5 preview + open button. Add an `onOpenHistory: () -> Void` stored property to `MenuBarView` and thread it through its initializer:

```swift
            // Recent history preview
            if !appState.recentHistory.isEmpty {
                Divider()
                HStack {
                    Text("Recent").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { appState.clearHistory() }
                        .buttonStyle(.borderless).font(.caption)
                }
                ForEach(appState.recentHistory) { record in
                    historyRow(record)
                }
                Button {
                    onOpenHistory()
                } label: {
                    Label("Open History", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
            }
```

Keep the existing `historyRow(_:)` helper (it already renders text + relative date + copy). Its `ForEach` now iterates `recentHistory`.

- [ ] **Step 3: Pass onOpenHistory when constructing MenuBarView**

In `AppDelegate.swift`, find `makeMenuBarHostingController()` (line 177) and the `MenuBarView(appState: appState, ...)` construction (line 180). Add the closure argument:

```swift
                    onOpenHistory: { [weak self] in
                        self?.openHistory()
                    },
```

Match the exact parameter list already used; insert `onOpenHistory` in the same position it is declared in `MenuBarView.init`.

- [ ] **Step 4: Update DockWidget count + expand action**

In `Sources/FlowVoice/Views/DockWidget.swift`, change the badge source from `appState.transcriptionHistory.count` (line 231) to `appState.historyCount`, and the `!appState.transcriptionHistory.isEmpty` guard (line 230) to `appState.historyCount > 0`. If the expand toggle should open the window, add an `onOpenHistory: () -> Void` property and call it from the history badge tap; thread the closure from wherever `DockWidget` is constructed in AppDelegate (grep `DockWidget(`), passing `{ [weak self] in self?.openHistory() }`.

- [ ] **Step 5: Build**

Run: `swift build`
Expected: Build succeeds.

- [ ] **Step 6: Manual verification**

Run the app (`swift run` or the Xcode scheme). Verify:
1. Dictate once. Confirm it appears in the menu bar "Recent" list.
2. Click "Open History". Window opens with the entry.
3. Type in search: list filters live. Clear search: all return.
4. Row actions: Pin moves it to top; Edit changes text and persists after reopening; Copy puts text on clipboard; Re-insert types text into a focused text field of another app; Delete removes just that row.
5. Quit and relaunch the app. History persists (not capped at 20).
6. If upgrading over an old build with existing UserDefaults history, confirm those old entries appear once and the `FlowVoice_TranscriptionHistory` key is gone (check `defaults read <bundleid> FlowVoice_TranscriptionHistory` returns nothing).

- [ ] **Step 7: Commit**

```bash
git add Sources/FlowVoice/App/AppDelegate.swift Sources/FlowVoice/Views/MenuBarView.swift Sources/FlowVoice/Views/DockWidget.swift
git commit -m "feat: open History window from menu bar and dock, wire re-insert"
```

---

## Self-Review Notes

- **Spec coverage:** Permanent store (Task 1-2), migration no-loss (Task 3), search (Task 2 + 5), re-insert/edit/delete-one/pin (Task 5-6), dedicated window (Task 5-6), recent preview in menu bar (Task 6), per-app `appName` capture (Task 4). Stats/export/sync excluded per spec.
- **Type consistency:** `addToHistory` signature updated everywhere it is called (AppDelegate:523, :542). `HistoryStore` method names identical across store, view, and tests. `TranscriptionStatus`/`TranscriptionRecord` defined once in Task 1, consumed thereafter.
- **Known ordering dependency:** Task 1 removes members that `AppState`/views reference; the module only fully compiles after Task 4 rewires them. Tasks 1 and 4 must be implemented and committed together (called out in Task 1 Step 6-7). Tasks 2 and 3 depend only on the Task 1 model file and their own tests, but `swift test` compiles the whole module, so run their tests after Task 4 lands. Executor: implement Task 1 -> Task 4 wiring -> then Tasks 2, 3 tests, or implement 1-4 in one pass before the first green `swift test`.
