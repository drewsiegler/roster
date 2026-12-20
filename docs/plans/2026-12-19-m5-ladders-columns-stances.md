# M5 Plan: Ladders, your own columns, and stances

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** approved by Drew on 2026-12-19. Parts 1 and 2 are done.

**Goal:** Drew can shape the ladders to fit the work, add any column to any list, and see where everyone stands on an issue.

**Architecture:** Three parts, each pushed and tried by Drew before the next one starts. RosterKit gets `LadderRepository`, `FieldRepository` and `StanceRepository`. Table columns stop being only Roster's own fields: a `ColumnID` is a built-in field, one of Drew's columns, or a stance on an issue. The Spectrum view takes the table's place in the middle of the window.

**Tech stack:** Swift 6, SwiftUI, AppKit, GRDB 7.12.1 on SQLCipher 4.22.0, Swift Testing. No new dependencies, entitlements or migrations: the four tables this needs have been in the database since the start.

**Spec:** `docs/SPEC.md` §4 (schema, derived values, ladders, stance scale), §5 (table, filter bar, detail column, Spectrum view, Settings), §9 (M5).

## What the tests showed (2026-12-19, fake data)

A release build with 8,000 people and orgs, 8 extra columns filled in on every one, and 96,000 stances. Something else was building at the time, so a quiet Mac is faster.

| Tested | Result | So the plan… |
|---|---|---|
| The people list, as it is now | 62 ms | |
| Reading one column's values | 12 ms | |
| Everyone's current stance on one issue, worked out in memory | 43 ms | does it this way (in the database it took 80 ms) |
| The list, three of Drew's columns and one stance column, in one go | 188 ms | doesn't: the list shows first, and only the columns in sight fill in right after |
| Sorting people by one of Drew's text columns | 83 ms | sorts in the database |
| Adding a level in the middle of a ladder, with 3,200 people to move up | 57 ms | |
| Deleting a text column with 8,000 values | 0.8 s | uses the bulk way, which left none of the deleted words in the search index |

## Changes to the spec (need Drew's OK)

1. **The Spectrum view opens in the middle of the window, where the table is.** The spec puts it in the right-hand column, which is about 340 points wide. Five columns of names don't fit there. In the middle they do, and clicking someone shows them on the right. The issue's own right-hand column gets a count for each stance and an **Open Spectrum** button.
2. **A stance can be deleted from the history,** after a question. Without this, a slip that's noticed after Roster locks stays in someone's history for good. Changing a stance still always adds a new one.
3. **Stances can't be dated after today,** like log entries. Earlier dates are fine.

## How the spec's open details are settled

**Ladders**
- A level can be renamed, removed, or added above any other, up to 7 on each ladder. Levels can't be reordered, since renaming does the same thing.
- Removing a level that's in use asks where its records go. It starts on the next level down, and "No level" is a choice too.
- The people and org ladders keep at least one level. The adversarial ladder can be emptied.
- The Going Cold setting stays on the same level when the numbers around it change. If that level is removed, it moves to the next one up, or to the top one.

**Columns**
- Types: Text, Long Text, Number, Date, Checkbox, Choice, Multiple Choice, Web Address. A column belongs to one kind of record.
- The type can't change once the column is made, except between Text and Long Text.
- Two columns of a kind can't share a name, and neither can one of Drew's and one of Roster's.
- Choices can be added, renamed, reordered and deleted. Deleting one that's in use asks first.
- Deleting a column asks first, says how many records have something in it, and can't be undone. Older backups still have it.
- A web address is plain text, like Website now. Roster doesn't open web pages.
- Filters: Choice, Multiple Choice and Checkbox by value, and any column by blank or not blank. Ranges of numbers and dates can come later, and sorting covers most of that.

**Stances**
- Setting the stance someone already has does nothing, unless there's a note.
- A stance with an older date goes into the history and doesn't become the current one.
- Nobody can be moved back to Unknown. Deleting the only stance from the history does that.
- The Unknown tray holds people and orgs with a current link to the issue, or to a campaign or event that's about it. Past links don't count.

**Undo**
- ⌘Z undoes values in Drew's columns and stances. Changes made in Settings aren't undone, as with link types.
- Adding or removing a level, or deleting a column, empties the undo history. What's in it would point to the wrong level or a column that's gone.

## Not in this plan

- Formulas, columns that point to another record, required columns, and starting values.
- Saved filters, and number or date ranges.
- Charts of how an issue moves over time, and the power map (SPEC §10).
- Importing (M6), and installing the real app, which needs its own OK.

## Global constraints

- No new entitlements, dependencies or migrations. `scripts/check-entitlements.sh` must pass on Debug and Release.
- Views never touch GRDB. Nothing logs a name, value, note, date or ID.
- Column, choice, level and issue names are private. They never show in the menu bar, a window title or an undo name, and they go in the encrypted database, never UserDefaults. Undo says only "Column Change" or "Stance".
- Dragging in the Spectrum never uses the system's drag and drop. That would put data on a pasteboard other apps can read, and draw the name outside the protected window.
- Every sheet, menu and popover is screen-share protected and closes on lock. Names and typed text are dropped then. Text typed in one of Drew's columns is saved first, like any other field.
- New text fields turn off what `keepTypingInsideRoster()` covers.
- Every UI action has a menu item, and everything works without the mouse, the Spectrum included.
- Colors never carry meaning alone: every stance and level shows its name.
- "Today" comes from `RecordsModel.today`.

## Review focus

Most likely to bite, each pinned to a test:

1. **Renumbering a ladder with things pointing at it.** Every record keeps its level's name; so do the Going Cold setting, the open filter and the table. Old undo steps are gone. (Task 1)
2. **Layouts saved before this change,** or naming a column or issue that's been deleted since. The list opens, keeps Drew's arrangement, and drops only what's gone. (Task 3)
3. **Locking or switching records while typing in one of Drew's columns.** The text is saved, to the right record and column. A number that can't be read never replaces the old one. (Task 4)
4. **Leaks.** No column, choice, level or issue name in the menu bar, undo names, logs or drag pasteboard, and no words of a deleted column in the search index. (Tasks 3, 4 and 8)
5. **Stances out of order.** Two on one day, one dated earlier, one deleted, one undone: the table, the filter, the detail column and the Spectrum always agree on the current one. (Tasks 6 to 8)

## Files

```
Packages/RosterKit/Sources/RosterKit/
  Models/ColumnID.swift               a built-in field, one of Drew's columns, or a stance on an issue
  Models/CustomField.swift            a column Drew made, its type and its choices
  Models/FieldValue.swift             reads, writes and sorts each type's stored text
  Models/Stance.swift                 the five levels, and one dated stance
  Models/FieldChange.swift, StanceChange.swift    undo
  Repositories/LadderRepository.swift, FieldRepository.swift, StanceRepository.swift
  Changed: RecordQuery, RecordRepository+Queries, TableLayout, RecordRow, SearchIndex, SampleData
App/Records/
  RecordsModel+Fields.swift, RecordsModel+Stances.swift
  Detail/CustomFieldRow.swift, StancesSection.swift, SpectrumSummary.swift
  Spectrum/SpectrumModel.swift, SpectrumView.swift, SpectrumColumn.swift
  Sheets/EditColumnView.swift, ColumnsView.swift, FilterView.swift, SetStanceView.swift, EditStancesView.swift
App/Settings/LadderSettingsView.swift, LadderModel.swift, ColumnSettingsView.swift, ColumnsModel.swift
Changed: RecordsModel, RecordsModel+Columns, RecordTableController and its extensions, FilterBar, DetailView, Sheet,
         RosterCommands, SidebarView, History, SettingsView, AppSettings
Tests: LadderTests, FieldRepositoryTests, FieldValueTests, StanceTests, ColumnQueryTests, PerformanceTests (RosterKit);
       LadderSettingsTests, ColumnTests, CustomFieldTests, FilterTests, StanceSectionTests, SpectrumTests (app)
```

---

# Part 1: Ladders

### Task 1: Changing ladders in RosterKit

**Interfaces**
- `LadderRepository(_ database:)`:
  - `rename(_ level: EngagementLevel, to: String) throws`
  - `add(_ name: String, above rank: Int?, adversarial: Bool, kind: RecordKind) throws`, where nil adds the first step
  - `remove(_ level: EngagementLevel, movingTo: Int?) throws`, where nil means no level
  - `countUsing(_ level: EngagementLevel) throws -> Int`, archived records included
- Each change returns `[Int: Int?]`, old rank to new rank, for the Going Cold setting and the open filter.
- `enum LadderError: Error { case emptyName, nameTaken, full, lastLevel, gone }`
- `RecordQuery.minimumEngagement` becomes `engagement: EngagementFilter?`, with `enum EngagementFilter: Hashable, Sendable { case atLeast(Int), opposedAtLeast(Int) }`

**Rules**
- Ranks stay 1, 2, 3… and −1, −2, −3…, with no gaps. One transaction renumbers the levels and the records.
- "Above" means further from zero, so above Adversary is Opposing coalition.
- `updatedAt` doesn't move, or Recently Touched would fill up.

- [ ] **Step 1: Failing tests** in `LadderTests`: each change at the bottom, middle and top of all three ladders; records follow their level, archived ones too; the 8th level, a blank or repeated name, and the last level are refused; a failure halfway changes nothing; the other ladders don't move; the opposition filter finds −3 and stronger, and nobody with a positive level or none.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Commit.

### Task 2: Settings → Ladders, and the opposition filter

- **Settings → Ladders** shows People, Orgs and Orgs (Adversarial), strongest at the top, with how many records are on each level. Names are edited in place. Each level has **Add Level Above** and **Remove…**, which the keyboard reaches too.
- For orgs, the Engagement filter gets a second group: "Wary or stronger" through "Lead adversary or stronger".
- Adding or removing a level empties the undo history.

- [ ] **Step 1: Failing tests** in `LadderSettingsTests`: each change with the main window open, and the table, chips, menus, filter and Going Cold follow; the question when a level is in use; a name typed and not finished when Roster locks; keyboard only; no level names in the menu bar; both filter groups, and Clear.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it and look at it. Update SPEC, run all checks, commit, push.
- [x] **Drew tries Part 1:** rename a level; add one in the middle and see people keep theirs; remove one that's in use; move an org from Partner to Adversary in one step, then find it with "Adversary or stronger".

# Part 2: Your own columns

### Task 3: Columns and values in RosterKit

**Interfaces**
- `enum ColumnID: Hashable, Codable, Sendable { case field(RecordField), custom(String), stance(String) }`, saved as one string: `"name"`, `"field:‹id›"`, `"stance:‹id›"`. `TableLayout.Column.id` and `RecordSort.field` use it, so layouts saved before this still open.
- `struct CustomField: Identifiable, Hashable, Sendable { id, kind, name, type: FieldType, choices: [Choice] }`, and `struct Choice: Codable, Hashable, Identifiable, Sendable { id, name }`. Values store a choice's ID, so renaming one doesn't touch them.
- `enum FieldType: String, CaseIterable, Codable, Sendable { text, longText, number, date, checkbox, choice, multiChoice, url }`
- `FieldRepository(_ database:, now:)`: `fields()`, `observeFields()`, `save(_:)`, `move(_:to:)`, `delete(_:)`, `countUsing(_:)`, `countUsing(choice:in:)`, `values(of fieldIDs:) -> [String: [String: String]]`, `set(_ value: String?, of:, for ids:) -> FieldChange`
- `RecordQuery` gains `fieldFilters: [FieldFilter]`. `enum FieldFilter: Hashable, Sendable { case isAny(String, of: Set<String>), isBlank(String), isNotBlank(String) }`

**Rules**
- A blank value is no row. An unticked checkbox is blank too, so "not ticked" finds everyone else.
- Numbers are stored with a point and no grouping, and read and shown the way the Mac's region writes them. They sort as numbers, choices in the order Drew put them in, and blanks come last both ways.
- A value moves the record's `updatedAt`.
- Deleting a column uses `SearchIndex.deleteInBulk`.
- The list shows before the values arrive. Only columns in sight are read.

- [x] **Step 1: Failing tests**
  - `FieldValueTests`: each type read, shown and sorted; "1,234.5" in US and German regions; nonsense refused.
  - `FieldRepositoryTests`: each change and refusal; a column for people doesn't show on orgs; undo after the column, the choice or the record is gone; deleting a column leaves no words in the index's own storage; text columns are searched.
  - `ColumnQueryTests`: sorting and each filter on each type; filters together; old layouts open; a layout with a deleted column.
  - `PerformanceTests`: with 10,000 records and 8 filled columns, the list, a sort and a filter each take under 100 ms, and the columns in sight arrive within 100 ms more.
- [x] **Step 2:** FAIL. **Step 3:** Implement, with fake columns in `SampleData`. **Step 4:** PASS. **Step 5:** Commit.

### Task 4: Making, showing and editing columns

- **New Column…** is in the Records menu and in the header's right-click menu: a name, a type, and choices if it has any. The column shows at the end of the table right away.
- **Edit Columns…**, in the same places and in **Settings → Columns**, lists every column of a kind: rename, reorder choices, delete, and whether it shows. The View → Columns menu stays only Roster's own, because the menu bar can't be hidden from a screen share.
- **In the table:** text, numbers and web addresses are typed in place. Choices open a menu, several choices a list with checkboxes, dates a calendar. Space or a double-click ticks a checkbox.
- **In the detail column:** all of Drew's columns for the kind, after the built-in fields.
- Something that isn't a number doesn't get saved. The old value comes back, with a line that says why.

- [x] **Step 1: Failing tests** in `ColumnTests` (making, showing, hiding, moving, deleting, widths and sort remembered, every kind, keyboard only, names nowhere in the menu bar) and `CustomFieldTests` (each type in the table and the detail column, Tab from cell to cell, undo, locking and switching records while typing, two records with the same column, a column deleted while its cell is open).
- [x] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it and look at it. Commit.

### Task 5: Filtering by columns

- **Filter…** in the filter bar and the View menu opens a sheet: choose a column, then its values, blank, or not blank. Each filter shows as a chip under the search field, with a button that takes it off. Clear takes them all off.

- [x] **Step 1: Failing tests** in `FilterTests`: one and several filters; taking one off; another kind's list doesn't keep them; Back brings them back; the column or the choice is deleted while it's filtering; keyboard only.
- [x] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it and look at it. Update SPEC, run all checks, commit, push.
- [x] **Drew tries Part 2:** add a "Neighborhood" choice column, fill it in for a few people, sort and filter by it; add a number and a checkbox column; type in one, lock, and see it kept; rename a choice; delete a column.

# Part 3: Stances and the Spectrum

### Task 6: Stances in RosterKit

**Interfaces**
- `enum StanceLevel: Int, CaseIterable, Codable, Sendable { activeOpponent = -2, opponent, neutral, ally, activeAlly }`
- `struct Stance: Identifiable, Equatable, Sendable { id, recordID, issue: RecordMatch, level, note: String?, recordedOn, createdAt }`
- `StanceRepository(_ database:, now:, zone:)`:
  - `history(of recordID:) -> [Stance]` and `observeHistory(of:)`, newest first
  - `current(on issueID:) -> [String: StanceLevel]`
  - `set(_ level:, on issueID:, for ids:, note:, day:) throws -> StanceChange`
  - `delete(_ id: String) throws -> StanceChange`
  - `observeSpectrum(of issueID:) -> AsyncThrowingStream<Spectrum, any Error>`, with everyone by level and the Unknown tray
- `RecordQuery` gains `stance: StanceFilter?`. `struct StanceFilter: Hashable, Sendable { issueID, levels: Set<StanceLevel>, includesUnknown: Bool }`
- `enum StanceError: Error { case inTheFuture, invalidDate, wrongKind, gone }`

**Rules**
- The current stance is the latest by date, then by when it was added. Every reader uses the same code for it.
- Only people and orgs have stances, and only on issues. Archived people and orgs aren't in the Spectrum.
- Undo takes back the rows it added, and nothing else. A new stance moves the record's `updatedAt`.

- [x] **Step 1: Failing tests** in `StanceTests`: each rule; two on one day; an older one added later; deleting the current one; undo and redo, also after another stance was added; someone at that level already, with and without a note; the Unknown tray through a direct link, a campaign and an event, a past link, and both at once; an issue deleted forever. `PerformanceTests`: a stance column, filter and Spectrum with 10,000 records and 100,000 stances, under 100 ms each on top of the list.
- [x] **Step 2:** FAIL. **Step 3:** Implement, with fake stances in `SampleData`. **Step 4:** PASS. **Step 5:** Commit.

### Task 7: Stances on people and orgs

- **Stances section,** after Links: one row for each issue with the current stance, its date and note. Opening a row shows the history. **+ Stance** adds one. Right-click a past one for **Delete from History…**; **Records → Edit Stances…** does it from the keyboard.
- **Records → Set Stance…** for one or many: issue, stance, date, note. It's in the right-click menu too.
- **Stance columns:** picked in Edit Columns…, one for each issue, for people and orgs. Double-clicking one opens a menu of the five.
- **Filter…** gets Stance: an issue, then any of the five or Unknown.

- [ ] **Step 1: Failing tests** in `StanceSectionTests`: adding, history order, deleting with the question, undo; many at once; the column, its sort with Unknown last, and its menu; the filter; an issue renamed, archived and deleted forever; locking with the sheet open; no issue names in the menu bar; keyboard only.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it and look at it. Commit.

### Task 8: The Spectrum view

- An issue's right-hand column shows the five counts, Unknown, and **Open Spectrum**. **View → Spectrum** opens it too, when an issue is selected. Back returns to the list.
- **Five columns,** from Active opponent to Active ally, with the Unknown tray underneath. Each has its name and count. Colors run from one side to the other, and every column says what it is.
- **Chips** for people and orgs. Clicking one shows that record on the right. ⌘-click and ⇧-click choose several.
- **Dragging** chips to a column records a stance dated today, and ⌘Z takes it back. From the keyboard, the arrow keys move between chips, and **Set Stance…** moves the chosen ones.
- **Filters:** people or orgs, and a tag.
- Dragging happens inside the window, with Roster's own gesture.

- [ ] **Step 1: Failing tests** in `SpectrumTests`: everyone is in the right column; dragging one and several; dropping in the same column, on Unknown and outside; undo; the drag pasteboard stays empty; filters; a stance set elsewhere shows up right away; locking in the middle of a drag; keyboard only; VoiceOver names; 1,000 people open in under half a second.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it in light and dark and look at it. Commit.

### Task 9: Review, docs and the last part

- [ ] A fresh reviewer reads all three parts, with the Review focus list. One fix pass, each fix starting from a failing test.
- [ ] `docs/SPEC.md`: the three changes, the settled details and §11. `CLAUDE.md`: new files, and anything building this teaches us.
- [ ] `scripts/test.sh`, `scripts/build.sh`, `scripts/build.sh Release`, and `scripts/check-entitlements.sh` on both. Expected: all pass. Push.
- [ ] **Drew tries Part 3:** set a few people's stances on an issue; change one and see the history; add a stance column and sort by it; open the Spectrum, drag someone, see it dated today, and undo; drag several; delete a mistake from the history.
- [ ] Check the log for errors, then tick the boxes.

**Done when:**
- A "Neighborhood" choice column can be added and sorted.
- An org can be moved from Partner to Adversary in one step, and the "Adversary or stronger" filter then finds it.
- A stance change shows up in the history.
- Dragging in the Spectrum view creates a new stance dated today.
- Every list still opens, sorts and searches in under a tenth of a second with 10,000 records.
