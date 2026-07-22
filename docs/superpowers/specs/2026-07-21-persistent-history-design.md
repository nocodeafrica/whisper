# FlowVoice — Persistent Searchable History

**Date:** 2026-07-21
**Status:** Approved design, pending implementation plan

## Problem

Today's dictation history has three user-facing failures:

1. **Loses old entries.** Capped at 20 records, stored as a single JSON blob in `UserDefaults` (`FlowVoice_TranscriptionHistory`). Old dictations vanish; the store is wiped if app data is cleared.
2. **Can't find anything.** No search or filter. History is a short scroll list in the menu bar.
3. **Can't reuse entries.** Only a copy button. No re-insert, edit, delete-one, or pin.

Goal: bring history on par with Wispr Flow — permanent, searchable, reusable — without unrequested scope (no stats dashboard, export, or cloud sync).

## Current State (as-built)

- `AppState.swift`:
  - `struct TranscriptionRecord: Identifiable, Codable` — `id, text, date, duration, wasEnhanced, status`.
  - `transcriptionHistory: [TranscriptionRecord]`, `maxHistory = 20`.
  - `addToHistory`, `clearHistory`, `saveHistory`/`loadHistory` encode the whole array to `UserDefaults` on every mutation (O(n) rewrite).
- `MenuBarView.swift`: renders `transcriptionHistory` as a scroll list; each `historyRow` shows text + relative date + copy button; a "clear" action.
- `DockWidget.swift`: history count badge, expand toggle, `onRetry(TranscriptionRecord)` callback.
- `TextInserter.swift`: existing component that inserts text into the focused app (reused for re-insert).
- `ContextDetector.swift`: existing component that detects the frontmost app (source of `appName`).
- Deployment target: macOS 14. App already uses the Observation framework (`@Observable`).

## Approach

**Storage: SwiftData** (native macOS 14, zero external deps, integrates with existing `@Observable`/SwiftUI). Rejected alternatives: GRDB+FTS5 (external dep + hand-written migrations, overkill for hundreds-to-low-thousands of rows); keeping UserDefaults (O(n) blob rewrite, no real search — doesn't fix root cause).

**History UI: dedicated window.** Menu bar keeps a short recent preview that opens the full window. Full browse/search/reuse lives in a real window with room to breathe.

## Design

### 1. Data model

Convert `TranscriptionRecord` from `struct` to a SwiftData model:

```swift
@Model
final class TranscriptionRecord {
    @Attribute(.unique) var id: UUID
    var text: String
    var date: Date
    var duration: TimeInterval
    var wasEnhanced: Bool
    var statusRaw: String        // TranscriptionStatus.rawValue (enums stored as raw)
    var isPinned: Bool
    var appName: String?         // frontmost app at insertion time (from ContextDetector)

    init(text: String, date: Date = .now, duration: TimeInterval = 0,
         wasEnhanced: Bool = false, status: TranscriptionStatus = .success,
         isPinned: Bool = false, appName: String? = nil) { ... }

    var status: TranscriptionStatus {
        get { TranscriptionStatus(rawValue: statusRaw) ?? .success }
        set { statusRaw = newValue.rawValue }
    }
}
```

- `TranscriptionStatus` stays a plain `Codable` enum; stored via `statusRaw` to keep SwiftData schema simple.
- Index on `date` (default sort). `id` unique.
- `ModelContainer(for: TranscriptionRecord.self)` created once at app launch, default store location (Application Support). Container/context injected into the SwiftUI environment.

### 2. One-time migration

On launch, a `HistoryMigrator` runs once:

1. If SwiftData store is empty AND `UserDefaults` key `FlowVoice_TranscriptionHistory` exists:
   - Decode the old `[TranscriptionRecord]` (Codable struct form kept as a private `LegacyRecord` decode type).
   - Insert each into the SwiftData context (preserving `id`, `date`, `text`, `duration`, `wasEnhanced`, `status`; `isPinned=false`, `appName=nil`).
   - Save context.
2. Delete the `UserDefaults` key so migration never re-runs and can't duplicate.

Idempotent: guarded by the key's presence + empty-store check. Nothing lost.

### 3. AppState changes

- Remove `maxHistory` cap and the manual `saveHistory`/`loadHistory` JSON logic.
- Hold a reference to the SwiftData `ModelContext`.
- `addToHistory(text:wasEnhanced:status:)`: build a `TranscriptionRecord` (populate `appName` from `ContextDetector` if available), insert, save.
- `recentHistory: [TranscriptionRecord]` — computed via a small fetch (last 5 by `date` desc) for the menu bar preview. History window uses its own `@Query`.
- `clearHistory()`: delete all records, save.
- Keep `recordingStartTime`/duration logic unchanged.

### 4. History window (new)

Standalone SwiftUI `Window` scene (or `NSWindow` via AppDelegate — chosen at plan time to fit the app's existing window handling). Opened from menu bar and dock.

Components:
- **Search field** — live filter via `@Query` with `#Predicate { $0.text.localizedStandardContains(query) }` (empty query = all). Debounced binding.
- **Filter control** — segmented: All / Pinned. (Per-app filter optional stretch, driven by distinct `appName` values; include only if cheap.)
- **List** — sorted `date` desc, pinned surfaced first. Each row:
  - Full text (multi-line, truncated with expand), timestamp (absolute on hover / relative default), duration, app name/icon if present.
  - Row actions: **Re-insert** (calls existing `TextInserter` into current frontmost app), **Copy**, **Edit** (inline `TextField`/editor, saves on commit), **Pin** toggle, **Delete** (single record).
- **States** — empty ("No dictations yet"), no-results ("No matches for '<query>'").

### 5. Menu bar / dock

- `MenuBarView`: replace the full scroll list with `recentHistory` (5) preview rows + an **Open History** button that shows the window. Keep clear-all (now clears the DB) behind a confirm.
- `DockWidget`: count badge sourced from a total-count query; expand toggle can also open the window.

### 6. Error handling

- Migration decode failure: log, leave UserDefaults key intact, continue with empty store (no crash, no data destruction).
- SwiftData save failure: surface via existing `statusMessage`/error path; never crash the dictation flow.
- Re-insert into an app that rejects insertion: fall back to clipboard copy + user-visible note (mirror existing `TextInserter` fallback).

### 7. Testing

- **Migration:** seed old UserDefaults blob -> run migrator -> assert N records in SwiftData, key deleted, no dupes on second run.
- **Search predicate:** insert known rows -> assert `localizedStandardContains` returns expected subset (case/diacritic-insensitive).
- **CRUD round-trip:** add -> pin -> edit -> delete single -> assert store state.
- **Cap removal:** insert > 20 records -> assert all persist.
- **recentHistory:** insert 8 -> assert exactly last 5 by date returned.

## Out of Scope (YAGNI)

Stats dashboard, export, cloud sync, multi-device. Not requested; can be added later against this same store.

## Open Implementation-Time Decisions

- `Window` scene vs AppDelegate-managed `NSWindow` — pick to match existing window/panel handling (`FloatingPanel`, `DockWidget`).
- Whether per-app filter ships in v1 or is deferred (include only if trivially cheap from `appName`).
