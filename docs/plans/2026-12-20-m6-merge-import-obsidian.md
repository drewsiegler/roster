# M6 Plan: Merging, importing, exporting, and wiki notes

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** approved by Drew on 2026-12-20.

**Goal:** Drew can bring in contacts from several spreadsheets and address books, and end up with one complete record for each person instead of three partial ones.

**Architecture:** Five parts, each pushed and tried by Drew before the next one starts. Merging comes first, because importing from several sources makes duplicates. Importing and merging stay apart: an import only adds records, and only Drew starts a merge. RosterKit gets `MergeRepository`, `DuplicateFinder` and `ImportRepository`, readers for CSV files and contact cards that hand both kinds of file to the same preview, and writers for CSV and JSON. A merge or an import is one database transaction and one undo step, kept as a `RowsChange`: the rows it touched, as they were.

**Tech stack:** Swift 6, SwiftUI, AppKit for the file panels, GRDB 7.12.1 on SQLCipher 4.22.0, Swift Testing. No new dependencies or entitlements. One migration, which only adds a table.

**Spec:** `docs/SPEC.md` §4 (schema, deleting, links, stances), §5 (bulk actions, undo, Wiki section), §6 (Obsidian), §7 (import and export), §9 (M6, M8).

## What the tests showed (2026-12-20, fake data)

An optimized build with 10,000 records. Something else was building at the time, so a quiet Mac is faster.

| Tested | Result | So the plan… |
|---|---|---|
| Importing 5,000 people, each with a link and a tag | 1.3 to 1.5 s | does it all in one transaction, with a progress bar |
| Taking those 5,000 out again | 0.7 s | lets ⌘Z undo a whole import |
| Comparing the emails, phones and names of 11,500 people | 45 ms | looks for duplicates on the spot, and stores no list of them |
| Apple's contact-card reader: permission | never asked for the address book | |
| Apple's reader: a card's tags (CATEGORIES) | left out | |
| Apple's reader: a damaged card in the middle of a file | stopped there, with no error, and dropped everyone after it | uses a small reader of Roster's own |

## Changes to the spec (approved)

1. **Merging is new, and only Drew starts one.** Two or more records can be merged into one, and **Find Duplicates…** lists the ones that look alike. Nothing is ever merged automatically, so the spec's Merge choice during an import goes away. Each row can be created or skipped.
2. **After a merge, the leftover record goes to the Archive.** It keeps its own fields, so a wrong merge can still be looked up weeks later. The other way would be deleting it right away. That's tidier, but then only ⌘Z or a backup could bring it back.
3. **Importing contact cards moves up from M8,** to right after spreadsheets. They share the same preview. Exporting contact cards stays in M8.
4. **Roster reads contact cards itself,** instead of using Apple's reader, for the reasons in the table.
5. **The wiki part goes last.** The spec had it first, but getting people in matters more right now.
6. **A small new table** remembers which records Drew said are *not* the same, so they aren't offered again.
7. **⌘Z after an import deletes the records it made,** for good and not into the Archive. Otherwise undoing an import of 2,000 people would leave 2,000 records there.

## How merging works

**Choosing.** Select 2 to 10 records of the same kind, then **Merge…** in the Records menu or the right-click menu. Records in the Archive have to be restored first.

**The sheet**
- It asks which record to keep, and starts on the one with the most filled in, or the oldest if that's a tie.
- It lists only the fields where they disagree, each with a pop-up. Each starts on the kept record's value.
- It says what comes along, like "3 links, 5 log entries and 2 tags", and that the others go to the Archive.

**What happens to everything**

| | |
|---|---|
| A field only one of them has | is filled in |
| Name, email, phone, website or address that wasn't chosen | goes into the notes, under "Also known as" or "Other contact info" |
| Any other value that wasn't chosen | stays on the record in the Archive |
| Notes | are joined, the kept record's first. The same text isn't repeated |
| Tags, several-choice columns | all of them |
| Checkboxes | ticked if any was |
| Links | move. Two that would read the same become one, with blanks filled in, and a second role goes in the link's note |
| A link between the merged records | goes away, and the sheet says so |
| Log entries | move. One they were both in lists the person once |
| Stances | move with their whole history, and the latest one is current. An exact repeat is kept once |
| Links to wiki notes | move |
| "Added" date | the earliest |

- Merging two issues moves everyone's stances to the one that's kept.
- ⌘Z undoes a merge in one step, until Roster locks.

**Find Duplicates…** (Records menu) lists groups that may be the same, the surest first, and says why:

1. the same email
2. the same phone number, however it's typed
3. the same name, also as "Lee, Jordan", and ignoring accents, capitals and periods
4. a similar name: the same last name, and one first name starts the other (J., Jo, Jordan) or only a middle name is different

- Each group has **Merge…** and **Not the Same**. "Not the Same" is remembered.
- Emails and phones under "Other contact info" in the notes count too, so a third source still matches after two have been merged.
- Nicknames like Bob and Robert aren't matched.
- It only makes a list. Nothing is merged until Drew opens the Merge sheet for a group and clicks Merge.

## How importing works

**Files**
- Spreadsheets: CSV from Excel, Numbers or Google Sheets. Commas, semicolons or tabs, with or without a BOM, in UTF-8, UTF-16 or the older Windows encoding. An `.xlsx` file has to be saved as CSV first, and the message says how.
- Contact cards: `.vcf` files in version 2.1, 3.0 or 4.0, one card or many, several files at once. A card for a company becomes an org. A damaged card is skipped and counted, and never stops the others.
- From the File menu, or by dropping files on the window.

**Matching columns** (spreadsheets only)
- Roster guesses from the headings, and Drew can change each one.
- The choices are the spec's, plus First Name and Last Name, which many exports have in place of one name.
- A linked-record column ("Organization") can hold several names with semicolons between them.

**The preview** lists every row, and each one says Create or Skip. All of them start as Create.
- A row that looks like someone already in Roster, or like another row in the file, says so ("Looks like Jordan Lee: same email"), by the same rules as Find Duplicates. Those come first, and can all be skipped at once, for a file that's imported twice.
- **An import never merges, and never changes the fields of a record that's already there.** The same person from three files is three records, until Drew merges them.
- A linked-record column does use an org that's already there with the same name, and adds the link to it. Otherwise 40 rows from one union would make 40 unions.
- A value that doesn't fit, like "soon" in a date column, goes into the new record's notes. The preview counts these.
- A row with no name uses its email as the name. With neither, it's skipped and counted.
- If an org's name matches more than one org, the preview asks which.
- **Tag everyone** adds a tag to every row, like "Tenant list 2026", so Drew can always tell where someone came from.

**Safety**
- Roster makes a backup first. If that fails, it says so and doesn't import.
- It's all or nothing, and ⌘Z undoes the whole import until Roster locks.
- At the end it says how many were added and how many look like someone else, with a **Find Duplicates…** button.
- Roster doesn't keep a copy of the file. At the end it reminds Drew that the file itself isn't encrypted.

## How exporting and wiki notes work

- **File → Export List as CSV…** writes the list that's showing, with its columns, filters and order.
- **File → Export Everything as JSON…** writes the whole database, the Archive too.
- Both need Touch ID, and warn that anyone can read the file.
- A cell that a spreadsheet app would run as a formula gets an apostrophe in front. An imported list could hide one that sends data out when the file is opened in Excel. Phone numbers that start with + stay as they are. Importing takes the apostrophe off again.
- **Wiki notes** work as §6 says: choose the vault in Settings → Obsidian, then **+ Link Note** on any record. Roster reads file names only, and never writes to the vault.

## Not in this plan

- Any merging that Drew didn't start, merging many groups at once, and nickname matching.
- More than one email or phone field on a record. Extra ones go in the notes, as the spec says. A column of Drew's own works too.
- Reading `.xlsx` files, remembering column matches from the last import, and pasting rows (SPEC §10).
- Reading a JSON export back in. Encrypted backups are for that.
- Exporting contact cards (M8), and installing the real app, which needs its own OK.

## Global constraints

- No new entitlements or dependencies. `scripts/check-entitlements.sh` must pass on Debug and Release, and it also fails on `import Contacts`, which nothing needs now.
- Views never touch GRDB. Nothing logs a name, value, file name, path or ID, or how a file failed to read in words that quote it.
- Roster never writes an imported file, a preview or an export anywhere but the database or the place Drew chose. No temporary files: exports aren't written with `.atomic`, which makes one.
- Every sheet is screen-share protected. Locking closes the sheets and file panels, stops an import before it's saved, and drops what was read. Each sheet's model has a `forget()`.
- Undo says only "Merge" or "Import". No name, column or file name in a menu, window title or tooltip.
- Hard delete still happens only from the Archive. Undoing an import is the one new exception, and only for records that import made.
- `v1_initial` and `v2_draft` don't change. The new migration is `v3_notDuplicate`, and it only adds a table.

## Review focus

The cases most likely to hurt, each with a test in the task that owns it:

1. **Merging loses something.** A test fills every table for three records, merges them, and accounts for every value (Task 1).
2. **Undo after a merge or import when something has changed since,** like a new log entry on the kept record. Undo steps run in order, so the later one has to come off first (Task 1).
3. **An import changes someone who's already there.** A test compares every existing record before and after, with a file full of the same names and emails (Task 5).
4. **A file that isn't what it says:** a renamed `.xlsx`, a huge file, quotes that never close, an empty file (Tasks 4 and 7).
5. **Locking in the middle of an import** saves all of it or none of it (Task 6).

---

## Part 1: Merging

### Task 1: Merge in RosterKit

**Files:** create `Models/RowsChange.swift`, `Models/Merge.swift`, `Repositories/MergeRepository.swift`; test `MergeTests.swift`.

**Interfaces (produces):**

```swift
/// The rows a big change touched, as they were. Undo puts them back, and takes out the ones it made.
public struct RowsChange: UndoableChange { }

public struct Merge: Equatable, Sendable {
    /// What each record has in a column, by record ID.
    public struct Conflict: Equatable, Sendable { public var column: ColumnID; public var values: [String: String] }
    public var ids: [String]
    public var kept: String
    /// Whose value wins, by column. A column that isn't here uses the kept record's.
    public var choices: [ColumnID: String]
}
public struct MergePreview: Equatable, Sendable {
    public var conflicts: [Merge.Conflict]
    public var links: Int, entries: Int, stances: Int, tags: Int, linksBetween: Int
}
public enum MergeError: Error { case needsTwo, tooMany, differentKinds, archived, gone }

public struct MergeRepository: Sendable {
    public func suggested(_ ids: [String]) throws -> Merge
    public func preview(_ merge: Merge) throws -> MergePreview
    public func merge(_ merge: Merge) throws -> RowsChange
}
```

- [ ] **Step 1: Failing tests.** One for every line of the table in "How merging works"; each `MergeError`; three at once; two issues with stances on both; the old words are found on the kept record by search; `updatedAt` moves and `createdAt` is the earliest; undo and redo leave the database the same, compared table by table; undo after a later change to the kept record; a half-written log entry that names a merged record names the kept one.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. Move rows with `UPDATE`, and join the ones that would collide first. **Step 4:** PASS. **Step 5:** Commit.

### Task 2: The Merge sheet

**Files:** create `App/Records/Merging/MergeEntry.swift`, `MergeView.swift`, `RecordsModel+Merging.swift`; change `Sheet.swift`, `RosterCommands.swift`, `RecordTableController+Menus.swift`; test `MergeSheetTests.swift`.

- [ ] **Step 1: Failing tests:** the menu items are on only for 2 to 10 of one kind; only fields that disagree show; changing which one is kept changes the pop-ups; Return merges, Esc cancels; keyboard only; the kept record is selected after; ⌘Z brings all of them back; an issue's stance column, filter and Spectrum follow a merge; an open draft is saved first; locking closes it and `forget()` empties it.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it in light and dark and look at it. Commit.

### Task 3: Find Duplicates

**Files:** create `Models/DuplicateFinder.swift`, `App/Records/Merging/DuplicatesView.swift`, `DuplicatesModel.swift`; change `Migrations.swift`, `MergeRepository.swift`; test `DuplicateFinderTests.swift`, `DuplicatesSheetTests.swift`.

```sql
-- Pairs Drew said aren't the same. The smaller ID goes first
CREATE TABLE notDuplicate (
  firstId  TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  secondId TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  PRIMARY KEY (firstId, secondId),
  CHECK (firstId < secondId)
);
CREATE INDEX notDuplicateSecond ON notDuplicate(secondId);
```

```swift
public struct DuplicateGroup: Identifiable, Equatable, Sendable {
    public enum Reason: Int, Comparable, Sendable { case email, phone, name, similarName }
    public var ids: [String]
    public var reason: Reason
}
extension MergeRepository {
    public func duplicates(of kind: RecordKind) throws -> [DuplicateGroup]
    public func keepApart(_ ids: [String]) throws
}
```

- [ ] **Step 1: Failing tests.** Alike: `Jordan Lee` with `Lee, Jordan`, `JORDAN LEE`, `Jordán Lee`, `J. Lee`, `Jo Lee`, `Jordan M. Lee`; `+1 (555) 010-0199` with `555.010.0199`; `A@Example.org` with `a@example.org`; an email under "Other contact info". Not alike: `Jordan Lee` with `Jordan Leeds`, `Ann Lee` with `Jordan Lee`, two blank emails, phone numbers under 7 digits, anyone in the Archive, pairs kept apart. A group is listed once, under its surest reason. Similar names are offered two at a time, so Jo Lee doesn't put Jordan Lee and Joanna Lee in one group. With 10,000 people it takes under a tenth of a second. The migration runs on a database that's in use and leaves the rest alone. In the sheet: Merge… comes back to the list, Not the Same stays gone after locking, and an empty list says so.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it and look at it. Update SPEC and CLAUDE.md, run all checks, commit, push.
- [ ] **Drew tries Part 1.** Check the log.

## Part 2: Spreadsheets

### Task 4: Reading CSV files

**Files:** create `ImportExport/DelimitedText.swift`; test `DelimitedTextTests.swift`.

```swift
public enum DelimitedText {
    public enum ReadError: Error { case empty, notText, isSpreadsheetFile, tooBig, unclosedQuote(line: Int) }
    /// Every row has as many cells as the longest one.
    public static func rows(in data: Data) throws(ReadError) -> [[String]]
}
```

- [ ] **Step 1: Failing tests:** a BOM; CR, LF and CRLF; quotes, doubled quotes, separators and line breaks inside quotes; semicolons and tabs; UTF-16 both ways; Windows-1252 accents; short and long rows; blank lines; each `ReadError`, with over 50 MB or 50,000 rows as too big; 50,000 rows in under a second.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Commit.

### Task 5: Matching and importing in RosterKit

**Files:** create `ImportExport/ImportColumn.swift`, `ImportedRecord.swift`, `ImportPreview.swift`, `Repositories/ImportRepository.swift`; test `ImportTests.swift`.

```swift
public enum ImportTarget: Hashable, Sendable {
    case ignore, field(RecordField), firstName, lastName, custom(String), newColumn(FieldType), tags, linked(RecordKind, LinkLabel)
}
/// What a row of a spreadsheet and a contact card both turn into.
public struct ImportedRecord: Equatable, Sendable {
    public struct Link: Equatable, Sendable { public var name: String, kind: RecordKind, label: LinkLabel, role: String? }
    public var kind: RecordKind, name: String, values: [ColumnID: String], tags: [String], links: [Link], notes: [String]
}
public struct ImportPreview: Equatable, Sendable {
    /// Who a row looks like, in Roster or earlier in the file, and why.
    public struct Lookalike: Equatable, Sendable { public var name: String, reason: DuplicateGroup.Reason }
    public struct Row: Identifiable, Equatable, Sendable { public var record: ImportedRecord, looksLike: Lookalike?, isSkipped: Bool }
    public var rows: [Row], skipped: Int, unfitting: Int
}
public struct ImportRepository: Sendable {
    public static func guess(_ headings: [String], for kind: RecordKind, fields: [CustomField]) -> [ImportTarget]
    public func preview(_ records: [ImportedRecord]) throws -> ImportPreview
    /// - Parameter progress: Called with the part that's done. Throw from it to stop, and nothing is saved.
    public func run(_ preview: ImportPreview, tag: String?, progress: (Double) throws -> Void) throws -> RowsChange
}
```

- [ ] **Step 1: Failing tests:** guesses for common Google, Excel, Action Network and Mailchimp headings; every line of "The preview" in "How importing works"; no record that was there changes, and no two rows become one; an org named in 40 rows is made once; an ambiguous org; a link that's there already isn't added twice; new columns of each type, with the choices found in the file; engagement by level name; stopping halfway leaves nothing; undo leaves the database the same, table by table, and none of the imported words in the search index; 5,000 rows in under 3 seconds.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Commit.

### Task 6: The Import sheet

**Files:** create `App/Records/Importing/ImportModel.swift`, `ImportView.swift`, `ColumnMatchingView.swift`, `ImportPreviewView.swift`; change `FilePanels.swift`, `RosterCommands.swift`, `RecordsView.swift` (dropping files); test `ImportSheetTests.swift`.

- [ ] **Step 1: Failing tests:** the acceptance file (BOM, quotes, line breaks in fields, an Organization column) from start to finish; each error in words that say what to do; skipping one row, and all that look like someone else; Find Duplicates… at the end; keyboard only; a failed backup stops it; the model stays quick while it runs; locking at each step, and in the middle of saving; ⌘Z and redo; dropping a `.csv`, several files, and a file of another type; the reminder at the end.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw each step and look at it. Update SPEC and CLAUDE.md, run all checks, commit, push.
- [ ] **Drew tries Part 2,** with made-up files from `docs/samples/`. They need an exception in `.gitignore`, which keeps every other CSV and contact card out of the repo. Check the log.

## Part 3: Contact cards

### Task 7: Reading cards, and the same preview

**Files:** create `ImportExport/ContactCards.swift`; change `ImportModel.swift`, `scripts/check-entitlements.sh`; test `ContactCardsTests.swift`, `ImportSheetTests.swift`.

```swift
public enum ContactCards {
    public static func records(in data: Data, orgLabel: LinkLabel) -> (records: [ImportedRecord], damaged: Int)
}
```

- [ ] **Step 1: Failing tests:** each line of the mapping table in SPEC §7; 2.1 with quoted-printable, 3.0 and 4.0; folded lines; escaped commas, semicolons and line breaks; `item1.EMAIL` as Contacts.app writes it; `tel:` addresses; a company's card; a damaged card in the middle; a photo of several MB; a file that isn't cards; 5,000 cards in under a second; the same person in a CSV and then in a card makes two records, and Find Duplicates lists them.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Update SPEC (§7, M8) and CLAUDE.md (no Contacts framework), run all checks, commit, push.
- [ ] **Drew tries Part 3.** Check the log.

## Part 4: Exports

### Task 8: CSV and JSON

**Files:** create `ImportExport/DelimitedText+Writing.swift`, `ImportExport/EverythingFile.swift`, `App/Records/Exporting/ExportView.swift`, `RecordsModel+Exporting.swift`; change `FilePanels.swift`, `RosterCommands.swift`; test `ExportTests.swift`, `ExportSheetTests.swift`.

- [ ] **Step 1: Failing tests:** the CSV has the list's columns, order and filters, with Drew's columns and stance columns; it reads back the same through `DelimitedText`; `=`, `@`, tab and `+`/`-` cells, with phone numbers and negative numbers left alone; the JSON has every row of every table except `draft`, `tableLayout` and the search tables; no file is written without Touch ID, after Cancel, or after locking; no other file appears in the container.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. Ask for Touch ID the way Show Recovery Key does. **Step 4:** PASS. **Step 5:** Run all checks, commit, push.
- [ ] **Drew tries Part 4.** Check the log.

## Part 5: Wiki notes

### Task 9: The vault, and linking notes

**Files:** create `Models/WikiNote.swift`, `Repositories/WikiRepository.swift`, `App/Settings/ObsidianSettingsView.swift`, `App/Support/VaultFolder.swift`, `App/Records/Detail/WikiSection.swift`, `App/Records/Sheets/LinkNoteView.swift`; test `WikiTests.swift`, `VaultFolderTests.swift`, `WikiSectionTests.swift`.

```swift
public struct WikiNote: Hashable, Sendable {
    public var relativePath: String
    public var title: String { get }
    public func url(inVault name: String) -> URL?
}
```

- [ ] **Step 1: Failing tests:** finding notes by name in folders, skipping `.obsidian/` and `.trash/`; links with spaces, accents, `&`, `#` and `?` in the name; a renamed note shows as broken, and Relink… fixes it; a vault that's missing or on a drive that isn't connected; a stale bookmark; the bookmark is the only thing in UserDefaults; nothing in the vault is opened, changed or added; undo; locking closes the sheet and drops the list of names; a vault with 10,000 notes.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Draw it and look at it. Commit.

### Task 10: Review, docs and the last part

- [ ] A fresh reviewer reads all five parts, with the Review focus list. One fix pass, each fix starting from a failing test.
- [ ] `docs/SPEC.md`: the six changes, the settled details, §9 and §11. `CLAUDE.md`: new files, and anything building this teaches us.
- [ ] `scripts/test.sh`, `scripts/build.sh`, `scripts/build.sh Release`, and `scripts/check-entitlements.sh` on both. Expected: all pass. Push.
- [ ] **Drew tries Part 5,** with a made-up vault. Check the log for errors, then tick the boxes.

**Done when:**
- Three partial records of one person become one, with nothing lost, and ⌘Z brings back all three.
- A messy sample CSV (with a BOM, quotes, line breaks inside fields and an Organization column) imports as people linked to orgs.
- The same people imported from a CSV and a `.vcf` file stay separate, show up in Find Duplicates, and become one only when Drew merges them.
- A multi-contact `.vcf` from Contacts.app imports correctly, and no Contacts permission prompt appears.
- Clicking a linked note opens it in Obsidian. Renaming that note makes the link show as broken, with "Relink…".
