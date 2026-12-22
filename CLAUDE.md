# CLAUDE.md: Roster

Roster is Drew's personal, Mac-only CRM for community organizing. It's an app that works like a spreadsheet of people, orgs, campaigns, events, places and issues, where every record can link to every other. Data is encrypted on disk, the app has no network access, and it unlocks with Touch ID. It has one user on one Mac, with no sync.

**Read `docs/SPEC.md` before starting any milestone.** It's the source of truth for behavior, the data model and the acceptance criteria. If the code and the spec disagree, ask Drew which one is right, then fix the other.

## Non-negotiables

These rules protect real people's information. Don't trade them for convenience. Stop and ask Drew before any change that touches them.

1. **No network.**
   - Never add `com.apple.security.network.client` or `.server`.
   - Never use URLSession, Network.framework, sockets, WebKit loading remote content, or any SDK that phones home.
   - Opening `obsidian://` URLs with `NSWorkspace` is fine.
   - So is opening a `mailto:` link when Drew asks to write to someone, or a `maps:` link when Drew asks to see an address on a map. Each holds one address and nothing else: no name, subject or text.
   - Allowed entitlements: `app-sandbox`, `files.user-selected.read-write`, `files.bookmarks.app-scope`, and `keychain-access-groups` listing only Roster's own group. Hardened Runtime is on.
   - Xcode adds its own when it signs, and these are allowed too: `com.apple.application-identifier` and `com.apple.developer.team-identifier` in any build, and `com.apple.security.get-task-allow` in Debug only. A Release build must never have `get-task-allow`.
   - `scripts/check-entitlements.sh` must pass after every build.
2. **Everything persistent is encrypted.**
   - User data lives only in the SQLCipher database or in encrypted backups of it.
   - Never write user data to UserDefaults, plain files, caches, temp files, logs, Spotlight, or the pasteboard. The one pasteboard exception is when Drew explicitly copies something.
   - UserDefaults holds only non-sensitive settings: timeouts, toggles and the vault bookmark.
3. **Never log user data.**
   - Use `os.Logger`, and never `print` records.
   - If anything user-derived must be interpolated, mark it `privacy: .private`. Better still, don't log names, notes, emails or record IDs at all.
4. **The key goes only from the Keychain to the database connection.**
   - Never put it in a String that outlives the open call, a log, UserDefaults or a file.
   - The only place it's ever displayed is the recovery-key screen.
5. **No new dependencies** beyond the vendored GRDB and SQLCipher.swift without Drew's OK. This includes dev tools that ship in the app.
6. **No real data in the repo.**
   - Sample data is obviously fake and DEBUG-only.
   - `.gitignore` covers `*.sqlite*`, `*.rosterbackup`, exports and the generated `*.xcodeproj`.
7. **Debug builds never touch real data.**
   - Debug uses bundle ID `io.github.drewsiegler.roster.debug`, which gets its own sandbox container and Keychain item.
   - Release is `io.github.drewsiegler.roster`.
   - Never point a debug build at the release container.
8. **Nothing gets in from outside, and nothing goes into the wiki.**
   - Register no URL schemes, App Intents or Shortcuts actions, Services or AppleScript dictionary. Nothing outside the app can open, query or point to a record.
   - Obsidian links go one way only, from Roster to the vault. Never write to the vault, and never offer a "copy link" that points back into Roster. Drew may publish the wiki, so treat it as public.

## Stack

- macOS 26+, Xcode 26 or later, the Swift 6 language mode with complete strict concurrency.
- SwiftUI with Observation (`@Observable`). Use AppKit only where SwiftUI can't: window `sharingType`, event monitors, `NSWorkspace` notifications, the pasteboard, open/save panels.
- GRDB 7.x linked against SQLCipher through the official `SQLCipher.swift` package (github.com/sqlcipher/SQLCipher.swift).
  - Upstream GRDB can't use SQLCipher through SPM without a fork, so GRDB is vendored at `Vendor/GRDB.swift`.
  - Its `Package.swift` is edited as the comments containing "GRDB+SQLCipher" describe.
  - `Vendor/README.md` records the pinned versions and how to update them.
- LocalAuthentication, Security (Keychain), CryptoKit.
- No Contacts framework. Roster reads vCards itself (SPEC §11, decision 35), because Apple's reader silently stops at a damaged card. Never use `CNContactStore`: it would ask for access to Drew's address book, and Roster doesn't need it.
- XcodeGen generates the project from `project.yml`. Edit `project.yml`, never `project.pbxproj`.
- Swift Testing (`import Testing`) for all tests.

## Layout

```
project.yml              XcodeGen spec: targets, configs, entitlements, signing
App/                     macOS app target: SwiftUI views, lock/onboarding UI, AppKit glue
  Records/               The main window. RecordsModel holds what it shows, and what's typed but not saved
    Table/               The AppKit table: RecordTableController and its extensions
    Columns/             Making and editing Drew's own columns, and editors for their values
    Stances/             Setting a stance, and its history in the detail column
    Spectrum/            An issue's Spectrum. SpectrumBoard has the rules for the mouse and the arrow keys
    Filters/             The filter bar, the Filter sheet, and the chips
    Merging/             Merge… and Find Duplicates…
    Importing/           File → Import CSV… and Import vCards…: reading the file, matching the columns, the preview and saving
    Exporting/           File → Export List as CSV…, Export vCards… and Export Everything as JSON…: the warning, Touch ID, and writing the file
    Finder/              Finding a record by name as Drew types. The Link sheet and ⌘K use it
    Wiki/                Linking a record to notes in Drew's Obsidian vault, opening them, and relinking renamed ones
    Detail/              The selected record
    RecordsModel+Email, EmailFile, +OutsideLinks    Logging a dropped email, and opening an address in the email app or Maps
    Sheets/              Questions the window asks (RecordsModel.Sheet)
  Icons/                 The app icon, one for each build. Icon Composer (inside Xcode) opens them
  Settings/              The Settings window, one file for each tab
  Vault/                 Welcome, lock, recovery and restore screens
  Support/               Locking, screen-share protection, undo, typing and text menu helpers, and where the Obsidian vault is (WikiVault)
  Roster.entitlements
AppTests/                Tests that run inside the Debug app (bundle ID, sandbox). TestWindow types, presses keys and clicks in a real window
Packages/RosterKit/      All non-UI logic. No SwiftUI or AppKit imports.
  Sources/RosterKit/
    Database/            AppDatabase, migrations, SQLCipher configuration, FTS
    Models/              GRDB record structs
    Repositories/        Read/write APIs the app uses
    Vault/               Key generation, KeyStore protocol, recovery-key encoding
    Wiki/                Finding the names of the notes in the Obsidian vault. It never opens one
    ImportExport/        BackupFile (write and check one), BackupStore (the folder), DelimitedText (reading and writing CSV), ContactCards (reading vCards), CardWriter (writing them), EmailHeaders (the top of an email, never the message), EverythingFile (the JSON export), and the import's guessing, preview and fitting
  Tests/RosterKitTests/
Vendor/GRDB.swift/       Vendored GRDB with SQLCipher enabled. Change it only as Vendor/README.md describes.
scripts/                 build.sh, test.sh, check-entitlements.sh, install.sh, and common.sh that they share
docs/SPEC.md             Product spec and milestone checklist
```

## Commands

```bash
xcodegen generate                               # after any project.yml change
swift test --package-path Packages/RosterKit --scratch-path ~/Library/Developer/Roster/RosterKit    # fast logic tests; run constantly
scripts/build.sh                                # Debug build of the app via xcodebuild
scripts/test.sh                                 # RosterKit tests plus app-target tests
scripts/check-entitlements.sh [app]             # fails if the sandbox is off or any network entitlement exists; checks the Debug build by default
scripts/install.sh                              # Release build copied to /Applications/Roster.app (Drew's real copy)
```

How they work:
- Build output goes to `~/Library/Developer/Roster`, outside the repo, because iCloud syncs `~/Documents`.
- The scripts find Xcode themselves, including on the Lennie drive. To run `swift` or `xcodebuild` directly, set `DEVELOPER_DIR` first.
- `build.sh` wraps `xcodebuild -project Roster.xcodeproj -scheme Roster -configuration Debug -destination 'platform=macOS' build`, after running `xcodegen generate`. `build.sh Release` makes a Release build. Pipe through `xcbeautify` only if it's already installed.
- `check-entitlements.sh` runs `codesign -d --entitlements :- <built .app>`. It fails if `app-sandbox` isn't true, if any `com.apple.security.network` key is present, if any entitlement outside the allowed list appears, or if a Release build has `get-task-allow`. It also greps `App/` and `Packages/RosterKit/Sources/` for `URLSession`, `NWConnection`, `import Network`, `import Contacts` and `CNContact`, and fails if the built app's Info.plist contains `CFBundleURLTypes`, if Hardened Runtime is off, if the signature is broken, or if the system `libsqlite3` is linked.

## Architecture rules

**Data flow and observation**
- Views never touch GRDB. The path is views → `@Observable` view models → RosterKit repositories → `AppDatabase`.
- Observe data with GRDB `ValueObservation`, bridged into `@Observable` models.
- Don't add GRDBQuery, SQLiteData or any other package that depends on upstream GRDB. They would need SQLCipher forks too.

**Session, keys and SQLCipher**
- While unlocked there is one `DatabasePool`, owned by the session/vault object. Locking closes it, and nothing else keeps a reference after lock.
- Keychain access goes through a `KeyStore` protocol.
  - The real one uses the data-protection Keychain (`kSecUseDataProtectionKeychain: true`) with `SecAccessControl` `.userPresence`, `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly` and `kSecAttrSynchronizable: false`.
  - Tests use an in-memory store. Tests never create real Keychain items.
- Open SQLCipher with the raw-key form (`x'<64 hex chars>'`) inside `Configuration.prepareDatabase`.
  - Then run `PRAGMA cipher_memory_security = ON`.
  - Confirm foreign keys are on.
  - Hold the key bytes in a single owner and overwrite them on lock (best effort).

**Data model**
- All record kinds share the one `record` table. The UI decides which columns show for each kind. Don't split it into per-kind tables.
- Links are directional rows. A symmetric link type is stored once and queried from both ends. Label a link with `name` when viewed from the `from` record and `inverseName` from the `to` record.
- Changing a stance inserts a new `stance` row and never updates an old one. The current stance is the latest row by (`recordedOn`, `createdAt`).
- Archiving is the normal delete. Hard delete happens only from the Archive, after a confirmation that lists what goes with the record (see SPEC §4).

**Obsidian**
- Links go one way only, from a record to a note. Read file names only, never note contents, and never write to the vault (see Non-negotiable 8).

## Conventions

- **IDs and dates.**
  - IDs are UUID strings.
  - Timestamps are ISO-8601 UTC strings.
  - Date-only fields are `YYYY-MM-DD`.
  - Column names are camelCase and match the Swift property names.
- **Migrations.**
  - Use GRDB `DatabaseMigrator` with one named migration per change (`v1_initial`, `v2_…`).
  - Never edit a migration after it may have run on Drew's real database; add a new one.
  - Never use `eraseDatabaseOnSchemaChange`.
- **Tests.** Every repository method gets a test, and every bug fix starts with a failing test. The encryption tests from M0 stay in the suite permanently.
- **Code style.** Keep files small, with one main type per file. Prefer plain structs and functions, and use a protocol only where a test double needs one.
- **macOS behavior.** Use standard controls, menus and keyboard behavior. Every UI action has a menu item, and the frequent ones use the shortcuts in SPEC §5.
- **UI copy.** Keep it plain and short. An error says what happened and what to do next. Apostrophes are curly (`WordingTests` checks). Use one name for each thing: "data file", "log entry", "linked note", "your columns".

## Workflow

- Work milestone by milestone (SPEC §9). Start each one with a short plan and get Drew's OK before writing code.
- A milestone is done when:
  - its acceptance criteria are demonstrated
  - `swift test` passes
  - the app builds
  - `check-entitlements.sh` passes
- Show the command output as evidence rather than just saying it works. Tick the boxes in `docs/SPEC.md`.
- **Check Drew's hands-on tests against the log before ticking a box.** "It worked" can mean only part of it was tried.
  - Roster logs what made it lock: `/usr/bin/log show --last 30m --info --style compact --predicate 'subsystem == "io.github.drewsiegler.roster"'`.
  - Log anything a check relies on with `.notice`. macOS soon forgets `.info` lines, even with `--info`.
  - **Debug → Start Over** in the Debug app moves the test vault aside and goes back to onboarding.
  - Give Drew menu paths, not shortcuts that end in punctuation.
- Commit at green points with clear messages.
- **Ask Drew before you:**
  - add an entitlement or a dependency
  - change the Keychain item format or the key/recovery-key encoding
  - write a migration that drops or rewrites data
  - change anything under Non-negotiables
- **Only Drew can do these:** Touch ID prompts, saving the recovery key, choosing his Apple Development team for signing (ask him for his Team ID for `project.yml`), and granting folder access.
- SPEC §11 records Drew's decisions and any open questions. Raise an open question before starting the milestone it affects.

## Gotchas

- **The data-protection Keychain needs real signing.** "Sign to Run Locally" isn't enough, because the app needs an application identifier backed by a provisioning profile. Use automatic signing with `DEVELOPMENT_TEAM` set in `project.yml`. If Keychain calls fail with `errSecMissingEntitlement` (-34018), signing is the cause.
  - `keychain-access-groups` is what makes Xcode embed a provisioning profile. The application identifier alone still fails with -34018.
  - The profile lasts a year (the first one ends 2027-12-19). When it runs out, the installed app won't open until `scripts/install.sh` is run again. The data isn't affected.
  - A new Mac has to be registered with Drew's developer account once: run `xcodebuild` with `-allowProvisioningDeviceRegistration`, after asking him.
- **Xcode adds test-only entitlements to the app it tests.** `test.sh` uses its own `DerivedData-Tests` folder so that copy never gets checked or installed.
- **`cipher_version` doesn't prove a database is encrypted.** SQLCipher opens a plain, unencrypted file if no key is set. The tests in `EncryptionTests.swift` check the bytes on disk.
- **SQLCipher and system SQLite must not mix.** Nothing may link the system `libsqlite3` or upstream GRDB. If you see duplicate-symbol warnings, or `PRAGMA cipher_version` returns nothing, the wrong SQLite is linked.
- **FTS5.** Check in M0 that the SQLCipher build includes FTS5 (`PRAGMA compile_options`). If it doesn't, tell Drew and fall back to indexed `LIKE` search behind the same search API.
- **Touch ID in tests.** `.userPresence` Keychain items prompt the user, so keep them out of automated tests.
- **Security-scoped bookmarks.** Wrap vault access in `startAccessingSecurityScopedResource()` / `stopAccessingSecurityScopedResource()`. If a bookmark is stale, refresh it. Only `WikiBookmark` does this. It asks for read-only access, never shows a prompt or connects a drive, and works off the main thread.
- **Screen-share protection.** `sharingType = .none` has to be applied to every window, including Settings and windows created later. Put `ScreenShareProtected` behind the content of every new scene and sheet. Check with `screencapture` on the running app: in Xcode's test runner a window can't go back from `.none`, though in the real app it can. Recheck after macOS updates, because developers have reported it failing on some versions. It doesn't cover the menu bar, which still shows up in captures, so never put record names or other user data in menu bar menus. Window titles show in the Window menu, so they never have a tag's or record's name in them. Pop-up menus, context menus, popovers and suggestion lists are covered, because `ScreenShareProtection` also watches while a menu is open. Use a sheet and not an alert for a question with a name in it, since an alert can be captured for a moment before it's hidden. The same goes for tooltips: never put a name or anything else Drew typed in `.help`. SwiftUI adds no tooltip of its own to text that's cut off.
- **macOS offers every window's title to Spotlight,** so it can find windows (27.4, `AppKitWindowTab` in the log). It was turned down 2,951 times out of 2,951 in a Debug build, and only the title, the window's number and a date were in it. There's no setting for it, so the rule about titles above is what keeps names out. `WindowTitleTests` checks it.
- **Don't call `pool.interrupt()` before closing the database.** It also cancels SQLite's last step of moving the WAL into the main file.
- **Locking has to cover everything.** That means every window, sheet, popover and the Settings window. Any open import, export or restore sheet is cancelled on lock.
- **Backups.**
  - Write them only with `AppDatabase.writeBackup`. It checks the copy with `quick_check` before it replaces anything. Damage in the last pages gets copied with no error, and `cipher_integrity_check` passes it.
  - Damage to the first page looks exactly like a wrong key. `VaultSession` tells them apart by trying the key on the newest backup.
  - A leftover `-wal` file beside a swapped-in database gets replayed over it. Never move a database into place while a WAL has anything in it.
  - An empty file opens as an empty database with any key, so check for Roster's tables before trusting a file.
  - The file's date moves every time the database opens. `AppDatabase.changeCount` says whether anything changed.
  - Close `RecordsModel` before `finishRestore()` and open a new one after it, even if it failed. `AppModel.finishRestore` does this. The window stays open through it, so anything that holds the model needs `.id(records.id)` above it.
- **Text menus and Services.** `TextMenus` trims the right-click menu of every text view as it opens, and makes text views refuse Services. Text views answer Services only for the old type name `NSStringPboardType`, so a test that asks with `.string` proves nothing.
- **Look Up has many ways in** (Force Click, three-finger tap, Control-Command-D, menu items), and it can ask the internet about a word. Don't block gestures one at a time. `QuietTyping` refuses the AppKit calls they all end in, and keeps text views from ever getting the Force Click recognizer. Turning it off after a click is too late for the first click in a field.
- **An Objective-C exception inside a Swift task** (an AppKit or Foundation call used wrongly) doesn't stop the app there. It crashes later, in whichever `@objc` main-actor method runs next, with `_checkExpectedExecutor` in the report. Look at what ran just before.
- **The records table is AppKit** (`NSTableView`), because SwiftUI's `Table` took seconds with 10,000 rows. A column is a `ColumnID`: one of Roster's own (`RecordField`), or one of Drew's (a `CustomField`'s ID). Never turn on `autosaveTableColumns`: it writes to UserDefaults. Empty the table before its columns change, because macOS redoes every row on screen for each column.
- **The window's undo reaches the model through `WindowUndo`,** behind everything in `RecordsView`. The table used to do it, and undo stopped working as soon as the Spectrum took the table's place. A test that sets `records.undoManager` itself can't notice that.
- **Undo doesn't tell text fields about the text it changes** (macOS 27.4, any text view that uses TextKit 2, which includes all of SwiftUI's). The screen would show the undone text while the old text got saved. `UndoneTextReporter` tells each text view whose text undo changed, and only those.
- **macOS undoes a deletion by taking away more.** Backspacing over what was just typed only shortens that undo step, in every Mac app, so ⌘Z removes the rest and the deleted words are gone for good. `DeletionUndo` makes deleting its own step for every text view.
- **Test text undo with `TestWindow.typeKeys` and `pressKey`.** They end the undo step after each key, as the event loop does in a running app. Without that, everything a test types is one step.
- **Text fields keep macOS out.** Every field that takes user data turns off autocorrect, spell check, text replacement, prediction and Writing Tools: `keepTypingInsideRoster()` in AppKit, `.autocorrectionDisabled()` and `.writingToolsBehavior(.disabled)` in SwiftUI. SwiftUI has no setting for the rest, so `QuietTyping` covers whatever has the cursor.
- **Drafts.** What's typed goes to `RecordsModel` on every keystroke and is saved on leaving the field, on locking and before any other change. A new editor has to do the same, or locking loses text. It also passes the ID of the record it was opened for, never "the open record": a view can outlast its record for a moment, and its text once ended up in the next record's notes.
- **Menu shortcuts beat text editing.** ⌘⌫ reaches the menu before the text view, so `RosterCommands.archive` checks who has the keyboard. Any new shortcut that means something in text needs the same.
- **Deleted words can stay in FTS5's index** even when no search finds them, and `optimize` doesn't remove them all. `SearchIndex.deleteInBulk` rebuilds the index. `SearchTests` looks for the words in the index's own storage; do the same for any new way to delete.
- **Rows move when an edit is saved.** A row number from a click is only good until the open cell closes. Look up the record's ID first.
- **The test app is never in front.** There, macOS ignores clicks, popover fades never end, and undo groups don't close by themselves. Set `groupsByEvent = false` on a test's undo manager. `TestWindow.clickMouse` and `drag` send real mouse events, and make the views under them take the first click. The fade as a window closes never ends there either, and each one keeps a thread. Once 64 had piled up, macOS couldn't open a file panel and a test stalled for a minute, so every window a test opens calls `closeCleanly()`.
- **Last contact is worked out from the log on each read, never stored.** In SQL it took 700 ms for 10,000 people. `LastContact.all` reads the log once and matches it up in memory, in about 36 ms. Lists ask for it only while they show or need it (`RecordQuery.readsLog`).
- **Ladder ranks move.** Adding or removing a level in Settings renumbers the others. Anything that holds a rank outside the database (a filter, a setting, an open sheet, an undo step) has to follow in `RecordsModel.laddersChanged`.
- **Drew's columns and choices can go away at any time.** Settings can delete one while a cell, a filter, a sheet, a sort or a layout still uses it. Whatever holds a column's or a choice's ID has to follow in `RecordsModel.fieldsChanged`.
- **Drew's columns load after the rows,** and only the ones that show (`RecordsModel.values`). With 10,000 records, reading three of them and a stance in one go with the list took 188 ms instead of 62. A cell that isn't filled in yet looks blank, so don't take blank to mean empty: read the database.
- **The current stance is worked out only in `CurrentStance`.** Lists, filters, stance columns, the detail column and the Spectrum all ask it, so they can't disagree.
- **The Spectrum is a `RecordsModel.Section`,** so undo, filters, selection and Back work in it as in any list. After a drop, `reloadSpectrum` fixes the rows on screen right away. Without that, the chip jumps back until the list has been read again. Its keys belong to `SpectrumColumns` alone: around the search field too, they took the arrows and Return from what Drew was typing.
- **An issue can go away at any time too.** Whatever holds an issue's ID has to follow in `RecordsModel.issuesChanged`.
- **SwiftUI's `TextField` doesn't tell VoiceOver its title,** only its prompt, and nothing once something is typed. Use `NamedTextField` for every text field (`WordingTests` checks). An AppKit field's label goes on its cell, because that's what VoiceOver asks.
- **`NSAppearance` doesn't turn on Increase Contrast for SwiftUI.** To test or draw it, use `.environment(\._colorSchemeContrast, .increased)`. `ContrastTests` measures the chips.
- **What only a color says, VoiceOver doesn't.** Put it in words as well: an archived row in a list has a mark called "Archived", and an opposing level's chip says "adversarial". `VoiceOverTests` checks that every control on every screen has a name.
- **In a SwiftUI `List`, `.tag` goes after `.badge`.** The other way around, the list doesn't know what the line stands for: it ignores clicks on it and never marks it as chosen. It broke most of the sidebar in M4, and no test noticed, because they all set `records.section` themselves. `SidebarTests` clicks every line.
- **Sorting 10,000 rows by a slow comparison takes longer than reading them.** In the first try, web addresses with the word-by-word comparison took 148 ms, long text took 153, and JSON functions took 170 to 235. Look at `RecordRepository+Queries` and run the speed tests before adding a sort.
- **Toggles in a grouped `Form` turn into switches with no name of their own.** Use `.toggleStyle(.checkbox)` in a `LabeledContent`.
- **A window that's just opening can drop the first `@FocusState` request,** when its fields arrive a moment later. `LadderSettingsView.placeCursor` asks until it takes.
- **"Today" is `RecordsModel.today`,** the Mac's local day. It moves at midnight, on waking and in a new time zone, and `upToDate(_:)` moves the list's query with it. Don't compare a follow-up with `Date.now`.
- **An alert on a window waits behind its sheet** until the sheet closes, and what was typed is gone by then. `SheetView` gives every sheet its own with `showsProblems(of:)`. Only the sheet that's open may show it. One that was closing used to take the message down with it, about one time in four.
- **Put `.focused` on the text field itself, never on a row around it.** A date picker in the row would count as that field, and saving the first part that's typed would take the cursor out of it.
- **macOS keeps closed sheets in memory,** with whatever their views hold, and `onDisappear` isn't always called. A sheet that holds many names or typed text gets a `forget()`, and `RecordsModel.sheet` calls it when the sheet closes. Put anything a Settings tab shows in a model that `RecordsModel.close()` empties.
- **Tab skips checkboxes and pop-up menus** unless Keyboard Navigation is on in System Settings. Use `KeyboardToggle` and `KeyboardPicker`, or give what they do a menu item or a shortcut. To move the cursor on Return, use `CursorMover`: `selectNextKeyView` does nothing while a text field has the cursor.
- **SwiftUI tells tests nothing about a window** until something asks for accessibility. `TestWindow` turns it on. A window that isn't in front also ignores Tab outside a text field, so `TestWindow` moves the cursor itself. Wait 50 ms between typing and Return, or the key arrives before SwiftUI has seen the text.
- **The rows of a table or the sidebar answer an older way of asking,** `accessibilityAttributeValue:`, and a menu's title comes with a font. `TestWindow` knows both, so `texts` includes them. To click a line of a SwiftUI `List`, use `TestWindow.clickRow`: a list chooses nothing unless its window says it's in front.
- **Built-in link types are found by `BuiltInLinkType.id`,** never by name, because Drew can rename them. Undo titles and menus never include a link type's name, since Drew can type anything there.
- **The speed tests fail while something else is building.** Check `uptime` first. The scrolling test also shares the Mac with every other app test. If it's the only one that fails, run it alone, and time the last commit's code the same way before blaming a change.
- **To time or picture the whole window, use `VaultView`.** `MainView` only says that tests are running.
- **Closing the database waits for every read,** with names still on screen. A read that can take seconds, like an import's preview, calls `AppDatabase.checkIsOpen()` along the way.
- **Opening Roster again doesn't restart it.** `open` brings a running copy to the front. Before a hands-on test, ask Drew to quit Roster first, and say what shows that it's the new version.
- **vCard parsing.** `CNContactVCardSerialization` asked for no permission, but it silently stopped at a damaged card, dropping everyone after it, and it has no categories. So Roster has its own reader in RosterKit: `CardReader` splits the lines, `CardProperty` decodes one, and `CardRecord` makes the record.
  - It reads the bytes once and never copies a photo. PHOTO, LOGO, SOUND and KEY are skipped as they're read, so 5,000 cards with photos (51 MB) take about a quarter of a second. Run the speed tests after changing `CardReader`.
  - A line that starts with a space or tab goes on from the one before. In quoted-printable, so does the next line after one that ends in `=`.
  - A card is damaged when a new one starts before it ends, or the file ends first. A damaged card is counted and the rest go on.
- **Only Drew merges.** Nothing merges records by itself: an import only adds them, and Find Duplicates… only makes a list.
- **A merge archives every record but the kept one.** So a value it replaces on the kept record has no other copy, and `MergeWork.replaced` puts it in the notes. A new one-value field gets that by being in `columns`.
- **A change that writes in a record's notes passes `writesNotes: true` to `RecordsModel.change`.** Otherwise the notes that are open look like Drew typed the difference, and the first ⌘Z takes only that away.
- **Anything dropped on the window can be a web link.** Check `isFileURL` before reading a URL, because `Data(contentsOf:)` would load it.
- **A new table that points to a record has to be handled by a merge.** `MergeWork` moves every row that points at the merged records, and `RowsChange.Table` lists the tables undo knows. Add a new one to both, or a merge leaves its rows behind on the record in the Archive.
- **An import puts in every record before any link,** so a linked name can find a row of the same file. A name in Roster still comes first.
- **An import saves off the main thread, in one `pool.write`.** From inside it, `Task.isCancelled` can't see the task that started it, so `ImportModel` checks a `StopFlag` between rows. Locking and Stop set it, and nothing is saved.
- **Undoing a big import rebuilds the search index** instead of deleting words one record at a time (`RowsChange.bulk`). Deleting them one by one took 18.9 seconds for 5,000 rows. Only the speed test notices if that's lost, because the result is the same.
- **`RowsChange` covers tags and Drew's columns too,** so undoing an import takes away the tags and columns it made. `RecordsModel.catchUp(withColumns:)` follows columns that undo or redo add or take away.
- **A sheet that changes from one step to the next hooks Return up to the new step's button a moment after the button shows.** A test waits for the button, then 150 ms (`ImportSheetTests.settle`). A `List` that appears with a new step takes the keyboard late too, so `ImportPreviewView.placeCursor` asks until it has it.
- **In code, "vault" is Roster's own encrypted one, and Drew's Obsidian vault is "wiki"** (`WikiVault`, `WikiFolder`, `WikiNote`). In what Drew reads, the Obsidian one is "your vault".
- **A note that can't be found isn't always broken.** `WikiVault.missing` gives nil when the vault itself can't be looked in, like when its drive isn't connected. Don't take nil for an empty set.
- **A note's address needs every character but plain letters and digits encoded.** A bare & or # cuts the name short, and Obsidian opens the wrong note. `WikiNote.url` does it.
- **An export writes straight into the file Drew chose,** with `Data.write` and no `.atomic`, which would write a temporary copy first. `ExportSheetTests` checks it with a folder that can't change. Touch ID comes before the save panel, and Roster checks it's still unlocked after each step, so locking writes nothing.
- **An export takes Drew's columns, levels and issues as they are when it writes,** not when the sheet opened. Settings can delete a column while the sheet is open (`ListExport.catchingUp`).
- **Find Duplicates… has to stay under a tenth of a second for 10,000 people.** Sorting them all by name in SQL took 40 ms, and checking each person against every group took 300. Run the speed tests after changing `DuplicateFinder`.