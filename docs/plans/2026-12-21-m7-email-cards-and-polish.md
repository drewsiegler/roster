# M7 Plan: Email, maps, contact cards and polish

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** approved by Drew on 2026-12-21, with the change to the privacy rules.

**Goal:** Roster is finished: ready for real people, able to log an email in seconds, and able to hand someone a contact card without handing over anything private.

**Architecture:** Five parts, each tried by Drew before the next one starts. Part 1 closes the small gaps that could lose something Drew typed or imported. Part 2 logs emails, starts new ones and opens addresses in Apple Maps, with no connection to any email account. Part 3 exports contact cards (this was M8). Part 4 is what Drew sees: the icon, the welcome and the empty lists. Part 5 comes last so that it covers everything: VoiceOver, display settings, speed and a fresh review. Then Roster is version 1.0, and the real app can be installed.

**Tech stack:** Swift 6, SwiftUI, AppKit, GRDB 7.12.1 on SQLCipher 4.22.0, Swift Testing. No new dependencies, entitlements or migrations.

**Spec:** `docs/SPEC.md` §2 (non-goals), §3 (privacy), §5 (screens, logging), §6 (Obsidian), §7 (import and export), §9 (M7, M8).

## What's there now (2026-12-21)

| Checked | Found | So the plan… |
|---|---|---|
| Logging | there's already an Email type, and an unfinished entry already survives a lock | fills in the same sheet (Task 7) |
| Files dropped on the window | CSV and vCard files only | adds `.eml` files (Task 7) |
| Email links on this Mac | macOS hands them to whichever app Drew has chosen | uses that setting and never asks which app it is (Task 8) |
| Map links on this Mac | `maps:` opens Maps, but `https://maps.apple.com` opens a browser | only uses `maps:` (Task 8) |
| App icon | there isn't one, so macOS shows a blank one, on the lock screen too | has Drew pick one (Task 12) |
| Every action in a menu | sorting is only by clicking a heading, and Back Up Now is only in Settings | adds both (Task 4) |
| Empty lists | the spec says they teach ⌘N, ⌘L and ⌘K; ⌘L is missing, and nothing mentions importing | rewrites them (Task 13) |
| Wording | 33 lines use a straight apostrophe and the rest a curly one | makes them all curly (Task 14) |
| VoiceOver | labels were added along the way, but never checked screen by screen | checks every screen (Task 15) |
| Settings | everything the spec lists is there | only checks the wording (Task 14) |
| Speed | 15 of 15 speed tests pass; the slowest search takes 83 ms, and the limit is 100 | measures the real app too: opening, unlocking and scrolling (Task 17) |

## One change to the privacy rules (approved)

CLAUDE.md's first rule says that opening `obsidian://` links is fine. This is added after it:

> So is opening a `mailto:` link when Drew asks to write to someone, or a `maps:` link when Drew asks to see an address on a map. Each holds one address and nothing else: no name, subject or text.

What it means: an email address goes to whichever app opens email links on the Mac, and a street address goes to Apple Maps. From then on, that app has it. Maps looks addresses up online, so Apple gets the address, but not whose it is. Roster itself still has no network access. Nothing else in the rules changes.

## Changes to the spec (approved)

1. **M8 becomes part of M7,** and exporting contact cards is no longer "nice-to-have, after v1".
2. **An email file can be logged.** Roster reads only the top of the file: who it's from and to, the date and the subject. It never reads the message or its attachments.
3. **The non-goal "Email or calendar integration"** becomes "Connecting to email or calendar accounts".
4. **A CSV's first row doesn't have to be headings.** The Match Columns step gets a checkbox, "The first row has headings". It starts unticked if that row has an email, phone number, web address or date in it, because then it's a person. Today that person would be used as headings and not imported.
5. **Set Stance and Set Follow-up keep what's typed when Roster locks,** encrypted, the way Log Interaction does.
6. **Set Stance can make a new issue.** ⌘Z takes back the stance and the issue together.
7. **View → Sort…** asks for a column and a direction. It's a sheet and not a submenu, because Drew's own columns can have private names, and a screen share can show the menu bar.
8. **Choosing a folder that isn't an Obsidian vault** (it has no `.obsidian` folder) asks first. Drew can still use it.
9. **The Debug copy gets its own icon,** so it can't be mistaken for the real one.
10. **Roster becomes version 1.0** at the end of Part 5.

## Not in this plan

- **An iPhone app and syncing.** Drew decided against both, so they come out of the spec's "Later" list.
- **Dragging a message straight out of Apple Mail.** Mail would first write it to a temporary file, unencrypted, and the rules don't allow that. Saving the email as a file and dropping that works.
- **Reading an email account, or anything with a calendar.**
- **Not the Same with 300 or more records of one name** stays slow. It's rare, and nothing is lost.
- **Old Mac spreadsheets with the wrong accents.** Saving the file again as UTF-8 fixes it.

## Global constraints

- No network, no new entitlements and no new dependencies. `scripts/check-entitlements.sh` passes after every build.
- Nothing logs a name, address, subject, value, file name, path or ID.
- No names or user data in the menu bar, window titles or tooltips.
- Every sheet is hidden from screen sharing. Locking closes sheets and file panels, and anything that holds a name or typed text has a `forget()`.
- Nothing is ever merged automatically, and an import only adds records.
- Every fix starts with a failing test. Commits go to `main` on this Mac. The repo is public, so **Drew is asked before every push.**

## Review focus

What this plan makes likeliest to go wrong. Each has a test in the task that owns it.

1. An exported card has something private in it, like a tag, a stance or notes that weren't ticked (Task 9).
2. An email is logged with the wrong person, because two people share an address (Task 7).
3. An address with odd characters in it adds a subject, some text or another person to the new email, or a street address opens in a browser (Task 8).
4. A real heading row that has a year or a number in it, like "2024 Dues", is taken for a person (Task 1).
5. A draft comes back for a record or an issue that was deleted since (Task 2).
6. ⌘Z after a new issue and stance leaves an issue with nothing in it (Task 3).
7. Sorting by a column of Drew's that was deleted while the sheet was open (Task 4).

---

## Part 1: The small gaps

### Task 1: A first row that isn't headings

**Files:** create `Packages/RosterKit/Sources/RosterKit/ImportExport/HeadingRow.swift`; change `App/Records/Importing/ImportModel.swift`, `ImportFile.swift`, `ColumnMatchingView.swift`; test in `ImportTests`, `ImportSheetTests`.

**Produces:** `HeadingRow.isLikely(_ row: [String]) -> Bool`, false if any cell is a whole email, phone number, web address or day. `ImportModel.hasHeadings: Bool`, which splits the rows again and guesses again when it changes.

- [x] Failing tests: `aFirstRowWithAnEmailIsAPerson`, `aHeadingWithAYearInItIsStillAHeading` ("2024 Dues", "Phone 1"), `untickingItImportsTheFirstRowToo`, `tickingItAgainTakesItBack`, `oneRowWithNoHeadingsCanBeImported`.
- [x] Without headings, columns are called "Column 1", "Column 2" and so on, and Roster guesses from the values. The first column that's mostly words starts as Name.
- [x] The checkbox works from the keyboard and is in the tab order before the columns.
- [x] Tests pass. Commit.

### Task 2: Drafts of a stance and a follow-up

**Files:** change `DraftRepository.swift`, `App/Records/FollowUpEntry.swift`, `App/Records/Stances/StanceEntry.swift` and the two sheets; test in `DraftTests` and `FollowUpTests`, and create `AppTests/StanceSheetTests.swift`.

**Produces:** `StanceDraft` and `FollowUpDraft`, both `Codable`, in the `draft` table under the kinds `stance` and `followUp`. No migration.

- [x] Failing tests: `lockingKeepsWhatWasTyped` for each sheet, `savingOrCancelingForgetsTheDraft`, `aDraftLeavesOutWhoeverWasDeleted`, `aDraftForADeletedIssueAsksForOne`, `anUntouchedSheetLeavesNoDraft`.
- [x] After unlocking, a draft is offered the same way as an unfinished log entry.
- [x] Exporting everything as JSON still leaves drafts out.
- [x] Tests pass. Commit.

### Task 3: A new issue from Set Stance

**Files:** change `App/Records/Stances/SetStanceView.swift`, `StanceEntry.swift`, `RecordsModel+Stances.swift`, `StanceRepository.swift`; test in `StanceTests`, `StanceSheetTests`.

**Produces:** a "New Issue…" choice at the end of the Issue pop-up, which shows a name field. `StanceRepository.set(_:on: .new(name:), for:)` makes the issue and the stances in one transaction and returns one change.

- [x] Failing tests: `aNewIssueIsMadeWithTheStance`, `undoTakesBackBoth`, `aNameThatsTakenUsesThatIssue`, `aBlankNameCantBeSet`, `withNoIssuesItStartsOnNewIssue`.
- [x] Tests pass. Commit.

### Task 4: Every action in a menu

**Files:** create `App/Records/Sheets/SortView.swift`; change `App/RosterCommands.swift`, `Sheet.swift`; test in `MenuTests`.

**Produces:** **View → Sort…** and **File → Back Up Now**.

- [x] Failing tests: `sortingFromTheMenuMatchesTheHeading`, `aColumnDeletedWhileSortingIsOpenIsLeftOut`, `backUpNowMakesABackup`, `everyRightClickActionIsInAMenu` (compares the right-click menus with the menu bar).
- [x] After Back Up Now, Roster says when the backup was made, or why it couldn't be.
- [x] Tests pass. Commit.

### Task 5: Is it a vault?

**Files:** change `WikiFolder.swift`, `WikiVault.swift`, `ObsidianSettingsView.swift`, `LinkNoteView.swift`; test in `WikiTests`, `WikiVaultTests`.

**Produces:** `WikiFolder.isVault(_ folder: URL) -> Bool`, which only checks that `.obsidian` is there and reads nothing in it.

- [x] Failing tests: `aFolderThatIsntAVaultAsksFirst`, `drewCanUseItAnyway`, `aVaultAsksNothing`.
- [x] A test that `#`, `?`, `&` and `%` in a note's name are all encoded in the `obsidian://` link. Drew's steps open one with a `#`, since only Obsidian can show whether it copes. (It doesn't: it cuts the name at the `#`, in every kind of link. Roster now says so instead of opening it.)
- [x] Tests pass. Commit.

**End of Part 1:** all the tests, both builds, then Drew tries it. Ask before pushing.

---

## Part 2: Email and maps

### Task 6: Reading an email file

**Files:** create `Packages/RosterKit/Sources/RosterKit/ImportExport/EmailHeaders.swift`; test in `EmailHeadersTests`.

**Produces:** `EmailHeaders.read(_ url: URL) throws -> EmailHeaders`, with `subject: String`, `date: Date?` and `people: [Mailbox]` (`name: String?`, `address: String`), from From, To and Cc. It stops at the first blank line, or after 1 MB, so **the message and its attachments are never read.**

- [x] Failing tests: `itStopsBeforeTheMessage`, `foldedLinesAreJoined`, `namesAndSubjectsInOtherAlphabetsAreRead` (RFC 2047, both kinds), `aNameWithACommaIsOnePerson`, `groupsAndRepeatsAreSortedOut`, `aDateInAnotherTimeZoneIsRight`, `aMissingOrBadDateIsNil`, `aFileThatIsntAnEmailSaysSo`.
- [x] Made-up sample files go in `docs/samples`, laid out the way two different email apps write them.
- [x] Commit.

### Task 7: Logging it

**Files:** create `App/Records/RecordsModel+Email.swift`; change `Logging.swift`, `LogView.swift`, `RecordsView.swift`, `RosterCommands.swift`, `Participant` and `InteractionRepository.swift`; test in `EmailLogTests`.

**Produces:** dropping an `.eml` file on the window, or **File → Log an Email…**, opens Log Interaction filled in: type Email, the email's date and time, the subject as the summary, and everyone whose address is in Roster.

- [x] People are matched by their email, and by the emails under "Other contact info" in their notes. The Archive is left out. If two people share an address, neither is added, and the sheet names both so Drew can choose.
- [x] Addresses that aren't in Roster are listed under the people, each with **Add**, which puts them in the entry as a new person with that address. Nobody is added unless Drew clicks it.
- [x] The sheet says that the message itself wasn't read. Nothing is saved until Drew clicks **Log**, and ⌘Z takes back the entry and anyone it added.
- [x] One email at a time. If a log entry is already waiting to be finished, that one opens first, and Roster says to drop the email again after.
- [x] Failing tests: `anEmailFillsInTheEntry`, `whoeverIsntInRosterIsOnlyAddedByDrew`, `aNewPersonKeepsTheAddress`, `aSharedAddressAsksWho`, `lockingKeepsItAsADraft`, `anUnfinishedEntryIsntReplaced`, `twoEmailsAtOnceAreRefused`, `aMissingDateStartsAtNowAndSaysSo`, `nothingIsMerged`.
- [x] Commit.

### Task 8: Writing to someone, and finding an address

**Files:** create `Packages/RosterKit/Sources/RosterKit/Models/OutsideLink.swift`; change `DetailView.swift`, `RecordTableController+Menus.swift`, `RosterCommands.swift`, `CLAUDE.md`; test in `OutsideLinkTests`, `MenuTests`.

**Produces:** `OutsideLink.email(to address: String) -> URL?` and `OutsideLink.map(of address: String) -> URL?`. Each link holds one address and nothing else. The first is nil if it isn't a single email address, and the second is nil if it's blank.

- An envelope button next to Email in the detail column, **Write Email…** in the right-click menu, and **Records → Write Email…**.
- A map button next to Address, **Open in Maps** in the right-click menu, and **Records → Open in Maps**. It's there for everything with an address: people, orgs, events and places.

- [x] Both are for one record at a time, so Roster never becomes a way to email a list.
- [x] The map link is `maps:` and never `https://maps.apple.com`, because a browser can open that one and send the address to a website.
- [x] Failing tests: `theLinkHoldsOnlyTheAddress` (both), `anAddressCantAddASubjectOrAnotherPerson` (`?`, `&`, `,`, line breaks), `aStreetAddressIsOneSearch` (`#`, `&`, accents, several lines), `theMapLinkNeverOpensABrowser`, `itsOnlyForOneRecordWithAnAddress`, `nothingOpensUnlessDrewClicks`.
- [x] If the app can't be opened, Roster says so. Commit.

**End of Part 2:** all the tests, both builds. Drew tries it with a real email saved from their own email app, dropped on the Debug copy and then cancelled, so nothing real is saved there. Ask before pushing.

---

## Part 3: Exporting contact cards

### Task 9: Writing a card

**Files:** create `Packages/RosterKit/Sources/RosterKit/ImportExport/CardWriter.swift`; test in `CardWriterTests`.

**Produces:** `CardWriter.file(_ people: [CardWriter.Person], includingNotes: Bool) -> Data`, vCard 3.0. `Person` holds only what a card may have: name, email, phone, website, address, one current org and role, and notes. Nothing else can reach the writer.

- [x] Failing tests: `aCardHasWhatTheSpecSays`, `nothingPrivateIsInIt` (a person with tags, engagement, stances, a follow-up, log entries and Drew's columns), `notesOnlyIfTicked`, `rostersOwnReaderReadsItBack` (commas, semicolons, line breaks, accents, emoji, lines over 75 bytes), `theOrgIsWorksAtThenMemberOf`, `aLinkThatEndedIsLeftOut`.
- [x] Commit.

### Task 10: The sheet

**Files:** change `ExportModel.swift`, `ExportView.swift`, `RecordsModel+Exporting.swift`, `RosterCommands.swift`; test in `ExportSheetTests`.

**Produces:** **File → Export vCards…**, for the selected people, or everyone in the People list if nobody is selected.

- [x] The sheet says how many people, lists what's in a card, says that the file isn't encrypted, and has "Include notes", which always starts unticked. If ticked, it says that notes can be private.
- [x] Failing tests: `itSaysHowManyPeople`, `orgsInTheSelectionAreLeftOutAndItSaysSo`, `notesStartUnticked`, `itNeedsTouchID`, `lockingWritesNothing`, `theFileNameHasNoNames`.
- [x] Commit.

### Task 11: Checks

- [x] Drew opens an exported card of a made-up person with the space bar in Finder, which shows it as Contacts would without adding it.
- [x] No Contacts permission is asked for, and the entitlements are the same as before.

**End of Part 3:** all the tests, both builds, then Drew tries it. Ask before pushing.

---

## Part 4: What Drew sees

### Task 12: The icon

- [x] Draw three ideas as pictures, each at full size and at the size of the Dock and the menu, light and dark. **Drew picks one,** or says what to change. Drew picked the rooster on 2026-12-22.
- [x] Make it with Apple's Icon Composer format, so macOS can tint it. The Debug copy gets the same icon in another color, with a band across it.
- [x] A test that both builds have an icon, and that they're different. Look at both in the Dock and on the lock screen. Commit.

### Task 13: The welcome and the empty lists

- [x] **Welcome:** three short points before Continue: it's encrypted on this Mac, there's no network, and the recovery key is the only spare key. Where to keep the key, and where not to: not on this Mac only, and not in a photo.
- [x] **The first empty People list** offers **New Person**, **Import CSV…** and **Import vCards…**, and teaches ⌘N, ⌘L and ⌘K.
- [x] **Other empty lists** each say what goes there and how to add one. The Archive and tags have no words under their titles today.
- [x] Failing tests for each, by what the screen shows. Draw them light and dark, and look. Commit.

### Task 14: The words

- [x] Read every line Roster shows, in one list. Make the apostrophes curly, use one name for each thing, and make sure each error says what to do next.
- [x] A test that no line shown has a straight apostrophe. Commit.

**End of Part 4:** all the tests, both builds, then Drew tries it. Ask before pushing.

---

## Part 5: The whole app

### Task 15: VoiceOver

- [x] A probe that lists what VoiceOver would say on every screen and sheet, in order.
- [x] Failing test: `everyControlHasAName`, over every sheet, Settings tab and main screen. Fix what it finds.
- [x] Table rows, stance dots, engagement levels and badges say in words what they show in color.
- [x] **Drew listens for five minutes,** with steps. Only listening shows whether it makes sense. Commit.

### Task 16: Other display settings

- [x] Draw the main screens with Increase Contrast, Reduce Motion, Reduce Transparency and Differentiate Without Color. Where color is the only sign, like stances in a table, add a shape or a word. Commit.

### Task 17: Speed in the real app

- [x] With 10,000 made-up records in the Debug copy: opening, unlocking, scrolling, searching, and opening the largest record. Anything Drew could feel (over 100 ms) gets fixed or explained. Commit.

Timed in the whole window with an optimized build, from the click until the screen shows it. The first number is with eight columns of Drew's own on every person, the second with none:

| | With columns | Without |
|---|---|---|
| Unlock, until the list shows | 280 ms | 230 ms |
| Switch to Orgs | 180 ms (was 384) | 160 ms |
| Switch to People | 220 ms (was 422) | 170 ms |
| Search, after the 150 ms pause in typing | 235 ms | 180 ms |
| Open a person | 140 ms | 110 to 145 ms |
| Open the biggest one (290 links, 500 log entries, 80,000 letters of notes) | 280 ms | 250 ms |

- **Fixed:** switching lists. macOS redid every row on screen for each column that changed, so the table is emptied first.
- **Explained:** opening a record is nearly all macOS laying out the form (84% of the time), and a search redraws the whole list. Doing better would mean replacing the form with one of Roster's own, which isn't worth it for a tenth of a second.
- Scrolling stays under 16 ms a frame, which a test checks.

### Task 18: A fresh review, then version 1.0

- [x] A reviewer who didn't write it reads all of M7. Fix anything that loses data, leaks, or stops Drew, starting from failing tests. It found no crash, leak or lost record, and 12 smaller things, which are fixed.
- [x] Tick the M7 boxes after Drew's tests, set the version to 1.0, and update the README's status.
- [ ] Ask before pushing. Then **ask about installing the real app** with `scripts/install.sh`, and give Drew the steps for the first launch and a small first import.
