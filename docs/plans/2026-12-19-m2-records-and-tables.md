# M2 Plan: Records and Tables

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** approved by Drew 2026-12-19, including the four spec changes below, commits to `main`, and a push after each part.

**Goal:** Roster holds records of all six kinds in tables that Drew can sort, search, filter and edit in place.

**Architecture:** All reading and writing goes through RosterKit repositories over the encrypted database, with a GRDB `ValueObservation` feeding one `@Observable` model in the app. The table is an AppKit `NSTableView` wrapped for SwiftUI. The sidebar, filter bar and detail column are SwiftUI.

**Tech stack:** Swift 6, SwiftUI, AppKit, GRDB 7.12.1 on SQLCipher 4.22.0, FTS5, Swift Testing. Nothing new is added.

**Spec:** `docs/SPEC.md` §4 (data model), §5 (interface), §9 (M2).

## What the test apps showed (2026-12-19, fake data, 10,000 rows, 10 columns)

| | SwiftUI `Table` | AppKit `NSTableView` |
|---|---|---|
| Scroll one step | 24 ms (smooth needs under 16) | 5 ms |
| Jump to a random page | 332 ms | 24 ms |
| Sort | never finished in 50 s; 1.1 GB of memory in one run | 81 ms |
| Return, Tab, Esc, double-click to edit | not reached | all work |

- **Search:** with 60-word notes in an encrypted database, the slowest search took 65 ms, including loading all 10,000 matches. These are release-build numbers.
- **Menus:** an open context menu has `sharingType = .readOnly`, so a screen share can see it, and sweeping on `didUpdateNotification` doesn't catch it. Its windows are in `NSApp.windows`, and setting `.none` on them while the menu is open works. Popovers were already covered.

## Changes to the spec that need Drew's OK

1. **The table is AppKit, not SwiftUI** (§5), for the reasons above.
2. **Column layout is saved in the encrypted database**, in a new `tableLayout` table, instead of `TableColumnCustomization`. Custom field and issue names will become columns in M5, and those mustn't reach UserDefaults.
3. **Undo is added.** ⌘Z undoes cell edits, tag and engagement changes, and archiving. The undo history is dropped on lock.
4. **One helper table, `searchEntry`**, gives each indexed item a stable number, so editing a record updates its search entry without scanning the whole index.

## Not in M2

| Left for | What |
|---|---|
| M3 | Links, the ⌘K palette, "Link to…" |
| M4 | Last contact, follow-ups and the overdue filter, Follow-ups / Going cold / Recently touched, Quick Log |
| M5 | Editing ladders, the opposition and stance filters, custom fields, stances |
| M6 | Import, export, backups |

M2 does show and set engagement, using the seeded ladders (both of them for orgs). The v1 migration creates every table in §4 now, so later milestones start from the full schema.

**Real people wait for backups.** After M2 Roster can hold real records, but nothing backs them up until M6. Either Drew waits, or the daily encrypted backup moves up to right after M2. That's Drew's call when M2 is done.

## Global constraints

- macOS 26+, Swift 6 language mode with complete strict concurrency. No new dependencies or entitlements.
- User data lives only in the SQLCipher database. Never log names, notes, emails or record IDs.
- Views never touch GRDB. Nothing keeps a reference to the database after lock.
- IDs are UUID strings. Timestamps are ISO-8601 UTC. Date-only fields are `YYYY-MM-DD`.
- Every repository method gets a test, written first. Every UI action has a menu item.
- Menu bar menus never contain names or other user data, because the menu bar can't be hidden from captures. "Set Engagement" and "Add Tag…" in the Records menu open a picker in the window.
- v1 may be edited until `scripts/install.sh` first runs. After that, only new migrations.

## Review focus

Things the spec doesn't mention that are most likely to bite, each pinned to a test:

1. **Roster locks while Drew is typing.** What was typed is saved before the database closes. (Task 4)
2. **A cell edit changes the sort order, or other data refreshes mid-edit.** The editor stays on the same record, and rows move only when editing ends. (Task 5)
3. **Odd search text** (`"`, `(`, `O'Brien`, `jordan@example.org`, `NOT`). Never an error, and every word matches as a prefix. (Task 2)
4. **A blank name.** It's refused and the old name stays. Esc on a brand-new untouched record removes it. (Tasks 1 and 5)
5. **Tags that differ only by case or spaces** (`Housing`, ` housing `). They're one tag. (Task 7)

## Files

```
Packages/RosterKit/Sources/RosterKit/
  Database/Migrations.swift, SchemaV1.swift, SeedData.swift, SearchIndex.swift
  Models/RecordKind.swift, Record.swift, RecordField.swift, RecordRow.swift, RecordQuery.swift,
         EngagementLevel.swift, Tag.swift, TableLayout.swift, DeletionSummary.swift
  Repositories/RecordRepository.swift, TagRepository.swift, LayoutRepository.swift
  SampleData.swift                      (#if DEBUG)
App/Records/
  RecordsModel.swift                    selection, query, observation, undo, saving
  RecordsView.swift, SidebarView.swift, FilterBar.swift, EmptyTableView.swift
  Table/RecordTable.swift               NSViewRepresentable
  Table/RecordTableController.swift     data source, delegate, cell editing
  Table/RecordTableView.swift           NSTableView subclass: keys
  Detail/RecordDetailView.swift, TagEditor.swift, EngagementPicker.swift
```

---

## Part 1: Storage and search

*Drew sees test results, not screens.*

### Task 1: Schema, seed data and records

**Interfaces produced:**

```swift
public enum RecordKind: String, CaseIterable, Codable, Sendable { case person, org, campaign, event, place, issue }
public struct Record: Codable, Identifiable, Equatable, Sendable   // every column of `record`; id: String
public enum RecordField: String, CaseIterable, Codable, Sendable {
    case name, sortName, pronouns, category, status, engagement, tags, email, phone, website, address,
         startsAt, endsAt, kind, createdAt, updatedAt, archivedAt
    public enum Style { case text, choice, date, dateTime, tags, readOnly }
    public func style(for kind: RecordKind) -> Style
    public static func fields(for kind: RecordKind) -> [RecordField]
}
public enum RecordError: Error, Equatable { case emptyName, fieldDoesNotApply, unknownLevel, notArchived }
public struct RecordRepository: Sendable {
    public init(_ database: AppDatabase)
    public func create(_ kind: RecordKind, name: String) throws -> Record
    public func record(id: String) throws -> Record?
    public func setText(_ value: String?, of field: RecordField, for ids: [String]) throws
    public func setNotes(_ notes: String, for id: String) throws
    public func setEngagement(_ rank: Int?, for ids: [String]) throws
    public func engagementLevels(for kind: RecordKind) throws -> [EngagementLevel]
    public func archive(_ ids: [String]) throws
    public func restore(_ ids: [String]) throws
    public func deletionSummary(for ids: [String]) throws -> DeletionSummary
    public func deleteForever(_ ids: [String]) throws
}
```

**Fields for each kind**, in default column order. Those in parentheses start hidden. `createdAt` and `updatedAt` are hidden, read-only columns for every kind.

| kind | fields |
|---|---|
| person | name, pronouns, engagement, tags, email, phone, (website), (address), (sortName) |
| org | name, category, engagement, tags, email, phone, website, (address) |
| campaign | name, status, startsAt *(date)*, endsAt *(date)*, tags, (website) |
| event | name, category, startsAt *(date and time)*, endsAt *(date and time)*, address, tags, (website) |
| place | name, category, tags, address, (website) |
| issue | name, tags, (website) |

- [ ] Write failing tests in `MigrationTests.swift`:
  - `v1CreatesEveryTableInTheSpec`: the table names equal the 12 in §4 plus `searchIndex`, `searchEntry` and `tableLayout`.
  - `seedsBothLaddersAndEveryLinkType`: 5 person levels, 10 org levels with −1 "Wary" to −5 "Lead adversary", and the 16 link types with their inverse names, `builtIn = 1`.
  - `openingAnM1DatabaseAddsTheSchema`, and `openingTwiceDoesNotSeedTwice`.
- [ ] Write failing tests in `RecordRepositoryTests.swift`:
  - create, read and set each field, for every kind
  - `blankNamesAreRefused` (`""`, `"  "` → `.emptyName`, old name kept); names are trimmed
  - `settingAFieldTheKindDoesNotHaveIsRefused` (pronouns on an org → `.fieldDoesNotApply`)
  - `peopleCannotHaveAdversarialLevels` and `unknownLevelsAreRefused` (→ `.unknownLevel`)
  - `clearingAFieldStoresNull`; every change moves `updatedAt`
  - `archivingAndRestoringKeepsEverything`
  - `onlyArchivedRecordsCanBeDeletedForever` (→ `.notArchived`)
  - `deletingForeverTakesWhatTheSpecSays`: links, stances, custom values, tags and wiki links go. An interaction with other participants stays. One with only this record is counted in `DeletionSummary` and deleted.
- [ ] Implement. `AppDatabase.init` runs the migrator after opening. `prepareDatabase` also sets `PRAGMA secure_delete = ON`.
- [ ] Run `scripts/test.sh`; all pass, including the M0 encryption tests. Commit.

### Task 2: Search, queries and live updates

**Interfaces produced:**

```swift
public struct RecordRow: Identifiable, Equatable, Sendable   // one table row: every field except notes, plus tags: [Tag]
public struct RecordSort: Equatable, Codable, Sendable { public var field: RecordField; public var ascending: Bool }
public struct RecordQuery: Equatable, Sendable {
    public enum Scope: Sendable { case active, includingArchived, archivedOnly }
    public var kind: RecordKind?                 // nil = every kind (Archive, tags)
    public var scope: Scope, searchText: String, tagID: String?, minimumEngagement: Int?, sort: RecordSort
}
extension RecordRepository {
    public func rows(_ query: RecordQuery) throws -> [RecordRow]
    public func observeRows(_ query: RecordQuery) -> AsyncThrowingStream<[RecordRow], any Error>
    public func observeRecord(id: String) -> AsyncThrowingStream<Record?, any Error>
    public func observeCounts() -> AsyncThrowingStream<[RecordKind: Int], any Error>
}
extension AppDatabase { public func rebuildSearchIndex() throws }
```

**Index design:** `searchEntry(id INTEGER PRIMARY KEY, source TEXT, sourceId TEXT, UNIQUE(source, sourceId))`. The FTS5 row number is `searchEntry.id`. Sources are `record`, `fieldValue` (types text and longText; `sourceId` is `recordId/fieldId`) and `interaction`. Options: `tokenize='unicode61 remove_diacritics 2'`, `prefix='2 3'`, `secure-delete = 1`. An interaction match returns every record that took part.

**Sort rules:** Name sorts by `sortName`, falling back to `name`. Text uses GRDB's localized standard collation. Blank text and dates come last in both directions. Engagement sorts with no level as 0, so for orgs it falls between the two ladders.

- [ ] Write failing tests in `SearchTests.swift`:
  - `findsAWordInsideANote`, in a custom field, and in an interaction (inserted with SQL)
  - `findsWordsByTheirStart` (`ten` finds "Tenants"), `ignoresAccents`, `allWordsMustMatch`
  - `oddSearchTextNeverFails`, with every string in Review focus 3; text with nothing to match on returns all rows
  - `editsAndDeletesUpdateTheIndex`, and `rebuildingGivesTheSameResults`
- [ ] Write failing tests in `RecordQueryTests.swift`: each filter alone and all together, each sort rule, and archived records hidden by default.
- [ ] Write failing tests in `ObservationTests.swift`: `rowsUpdateAfterAnEdit`, and `lockingEndsEveryObservationAndClosesTheDatabase` (through `VaultSession.lock()`).
- [ ] Implement, run, commit.

### Task 3: Sample data and the speed test

**Interfaces produced:** `SampleData.generate(count: Int, into: AppDatabase) throws`, `#if DEBUG`. Names like "Sample Person 0412", `@example.org` addresses, 555-01xx phone numbers, 60-word notes, 20 tags, all six kinds.

- [ ] Write a failing test, `sampleDataIsObviouslyFakeAndCoversEveryKind`.
- [ ] Write `PerformanceTests.swift`: with 10,000 records, the slowest of 20 runs of each of `"zanzibar"` (1 match), `"sample"` (all) and `"sa"` takes **under 100 ms**. `scripts/test.sh` runs this suite with `-c release -Xswiftc -DDEBUG`; normal runs skip it.
- [ ] Implement. Commit and push. **Show Drew the numbers.**

---

## Part 2: The window

*Drew can try: adding records of each kind, browsing 10,000 fake ones, and editing in the detail column.*

### Task 4: Sidebar, table, detail column and saving

**Interfaces produced:**

```swift
@MainActor @Observable final class RecordsModel {
    enum Section: Hashable { case kind(RecordKind), archive, tag(String) }
    init(database: AppDatabase)
    var section: Section; var query: RecordQuery; var selection: Set<String>
    private(set) var rows: [RecordRow]; private(set) var counts: [RecordKind: Int]; private(set) var detail: Record?
    func newRecord(_ kind: RecordKind?)          // nil = the current kind
    func edit(_ field: RecordField, to value: String?, for ids: [String])
    func draftNotes(_ text: String)              // saved 0.5 s after the last keystroke
    func saveDrafts()
    func close()                                 // saves drafts, cancels observations, clears rows and undo
}
```

`AppModel` creates it on unlock. `AppModel.lock(_:)` calls `close()` before `vault.lock()`. `VaultSession.State.unlocked` still owns the database.

- [ ] Write failing tests in `RecordsModelTests.swift` (temporary database, in-memory key):
  - `lockingSavesWhatWasBeingTyped`, for notes and for a field
  - `closingDropsEverything`: rows, detail, selection, undo and tasks
  - `switchingSectionsKeepsEachKindsSort`, and `newRecordsAreSelected`
- [ ] Write a failing test in `ScreenShareProtectionTests.swift`: `menusAreHiddenWhileOpen`. Then have `ScreenShareProtection` also sweep on `NSMenu.didBeginTrackingNotification` and each time a submenu opens.
- [ ] Build the window:
  - `NavigationSplitView`. The sidebar has the six kinds with counts, Archive, and Tags.
  - The table is read-only in this task, with multi-select and 24-point rows. Archive and tag lists mix kinds, with columns name, kind, category, tags and updatedAt (plus archivedAt in Archive).
  - The detail column has the name and kind icon, engagement chip, fields, and notes. Category suggests the §4 values but takes any text. With several records selected, it shows how many.
  - Empty state: "No people yet. Press ⌘N to add one." ⌘L and ⌘K join it in M3 and M4.
- [ ] Menus: File → New Record (⌘N), New (a submenu with the six kinds), View → the six kinds (⌘1 to ⌘6). ⇧⌘N opens the kind picker. Debug → Generate 10,000 Sample Records, and Rebuild Search Index.
- [ ] Run all checks, look at every screen in light and dark, commit and push. **Drew tries it.**

---

## Part 3: Editing like a spreadsheet

*Drew can try: editing cells with the keyboard, undo, sorting, and moving, resizing and hiding columns.*

### Task 5: Editing in place, and undo

**Behavior:**
- Return edits the selected row's Name cell. A double-click edits the cell that was clicked.
- Return saves and goes back to the table. Tab and ⇧Tab save and move to the next or previous **text** cell, staying on the row. Esc cancels.
- Double-clicking an engagement or status cell opens its menu, a date cell opens a date picker, and a tags cell opens the tag editor. From the keyboard, those are in the detail column and the Records menu.
- ⌘N adds "New Person" (or the kind's name) and starts editing it with the text selected.

- [ ] Write failing tests in `RecordTableTests.swift`, sending key and mouse events to a table in a window, as the test app did:
  - `returnEditsTheName`, `tabSavesAndMovesOn`, `shiftTabGoesBack`, `escapeKeepsTheOldValue`, `arrowsWorkAfterEditing`
  - `doubleClickEditsThatCell`
  - `editingTheSortedColumnKeepsTheEditorOnTheSameRecord`, and `aRefreshDuringEditingKeepsTheText`
  - `escapeOnANewUntouchedRecordRemovesIt`
  - `aBlankNameKeepsTheOldOne`
  - `lockingWhileEditingACellSavesIt`
- [ ] Write failing tests in `RecordsModelTests.swift`: `undoAndRedo` for a field, a change to several records at once, and archiving.
- [ ] Implement, run, commit.

### Task 6: Sorting and saved column layout

**Interfaces produced:**

```swift
public struct TableLayout: Codable, Equatable, Sendable {
    public struct Column: Codable, Equatable, Sendable { public var id: String; public var width: Double; public var isVisible: Bool }
    public var columns: [Column]; public var sort: RecordSort
}
public struct LayoutRepository: Sendable {
    public init(_ database: AppDatabase)
    public func layout(for list: String) throws -> TableLayout?     // a RecordKind's raw value, "archive" or "tag"
    public func save(_ layout: TableLayout, for list: String) throws
}
```

- [ ] Write failing tests:
  - `layoutSurvivesLockingAndReopening`
  - `aFieldAddedLaterAppearsHiddenAtTheEnd`, and `unknownColumnsAreIgnored`
  - `nameCannotBeHidden`
  - `nothingAboutColumnsReachesUserDefaults`: the app's defaults domain has no `NSTableView` keys, and `autosaveTableColumns` is off
  - `scrollingTenThousandRowsIsSmooth`: 200 steps of three rows average **under 16 ms**
- [ ] Clicking a header sorts by it, and again reverses. Dragging moves and resizes columns. Right-clicking the header, or View → Columns, shows and hides them.
- [ ] Run all checks, commit and push. **Drew tries it.**

---

## Part 4: Tags, filters, and the Archive

*Drew can try: tagging several records at once, searching notes, archiving, restoring, and deleting forever.*

### Task 7: Tags

**Interfaces produced:**

```swift
public struct Tag: Codable, Identifiable, Equatable, Hashable, Sendable { public var id, name: String; public var color: String? }
public enum TagError: Error, Equatable { case emptyName, nameTaken }
public struct TagRepository: Sendable {
    public init(_ database: AppDatabase)
    public func observeTags() -> AsyncThrowingStream<[(tag: Tag, count: Int)], any Error>
    public func add(_ name: String, to ids: [String]) throws -> Tag      // finds the tag or creates it
    public func remove(_ tagID: String, from ids: [String]) throws
    public func rename(_ tagID: String, to name: String) throws
    public func delete(_ tagID: String) throws                           // records stay
}
```

- [ ] Write failing tests: `tagsIgnoreCaseAndOuterSpaces`, `addingTwiceKeepsOne`, `blankTagsAreRefused`, `renamingToATakenNameIsRefused`, `deletingATagKeepsItsRecords`, `theSidebarCountsSkipArchivedRecords`.
- [ ] The tag editor is a token field with suggestions, in the detail column and from the tags cell. In the sidebar, right-clicking a tag offers Rename… and Delete Tag….
- [ ] Implement, run, commit.

### Task 8: Filter bar, bulk actions, and the Archive

- [ ] Filter bar: search (⌘F), tag, engagement at or above a level (people and orgs), Include Archived, and Clear. Esc in the search field clears it. Typing waits 150 ms before searching. When nothing matches, the table says so and offers Clear Filters.
- [ ] Bulk actions for the selection, in the context menu and the Records menu: Add Tag…, Set Engagement (both ladders for orgs, with the adversarial levels under their own heading), and Archive (⌘⌫). In the Archive: Restore and Delete Forever….
- [ ] The Delete Forever confirmation names the record, or gives the number of records, and lists what goes with them from `DeletionSummary`. It says this can't be undone. Cancel is the default button.
- [ ] Write failing tests in `RecordsModelTests.swift`:
  - `bulkActionsTouchOnlySelectedRowsThatAreShowing`: filtering out a selected row removes it from the selection
  - `archivingMovesTheSelectionToTheNextRow`
  - `deletingForeverCannotBeUndone`: it clears the undo history
  - `clearingFiltersKeepsTheSection`
- [ ] Implement, run, commit.

### Task 9: Finish M2

- [ ] Show each acceptance item:
  - Every kind can be created, edited and archived with only the keyboard (`RecordTableTests`, then Drew by hand).
  - A search finds a word inside a note (`SearchTests`, then Drew by hand).
  - 10,000 records scroll smoothly, and search takes under 100 ms (`scrollingTenThousandRowsIsSmooth`, `PerformanceTests`, then Drew by hand).
- [ ] Try screen captures of the main window with a context menu, a popover and the tag editor open. All are refused or blank.
- [ ] Have a fresh reviewer check the whole M2 diff. Fix what's real, each with a failing test first.
- [ ] Run `scripts/test.sh`, Debug and Release builds, and `check-entitlements.sh` on both.
- [ ] Update `docs/SPEC.md` with the four changes above, and `CLAUDE.md` with the layout, the table decision and the menu finding. Replace the `TableColumnForEach` gotcha.
- [ ] Check Drew's hands-on steps against the log where it can show them, tick the M2 boxes, commit and push.
