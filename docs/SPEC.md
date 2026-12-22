# Roster: Product Spec (v1)

*A personal, Mac-only CRM for Drew's community organizing. Drafted 2026-12-19.*

---

## 1. What it is

Roster is a small native Mac app that feels like a spreadsheet of people and organizations, except that any row can link to other rows. A record holds:

- contact info, notes and tags
- an engagement level
- a follow-up
- a log of interactions
- a stance on each issue
- any extra columns Drew adds

All data is encrypted on his Mac. The app has no network access and unlocks with Touch ID.

It has one user on one Mac, with no accounts, no sync and no server.

## 2. Goals and non-goals

**Goals**
- **Fast capture.** Adding a person or logging a 1:1 takes seconds and works mostly from the keyboard.
- **Feels like a spreadsheet.** Tables can be sorted and filtered, cells are edited in place, and Drew can add his own columns.
- **Relational.** People, orgs, campaigns, events, places and issues all link to each other. Each link has a label that reads correctly from either side.
- **Built for organizing.** It has an engagement ladder, an adversarial ladder for orgs, follow-ups, a "going cold" list, and an issue-by-issue spectrum of allies.
- **Private by construction.** Data is encrypted at rest, and the app has no network entitlement. Nothing leaves the Mac unless Drew exports it.
- **Links out to Drew's Obsidian wiki, one way only.** A record can point to wiki notes. Nothing from Roster goes into the vault, not even a link, because the wiki may be published.

**Non-goals for v1**
- Sync, an iPhone or iPad app, multiple users, sharing.
- Connecting to email or calendar accounts, mass messaging, pulling data from social media.
- Mac App Store distribution. v1 is built locally.
- Looking up or "enriching" contacts from the web. This will never be added.

## 3. Security and privacy model

### Threats it handles
- A Mac that is lost, stolen or seized while powered off or locked.
- Copies of the data file ending up somewhere else: a Time Machine drive, a cloud backup, a misplaced export.
- Other apps on the Mac reading the data.
- Accidental exposure, such as sharing the screen in a meeting or leaving an unlocked Mac unattended.
- The app itself leaking data through the network, logs, analytics, Spotlight or crash reports.

### Out of scope
Malware running as Drew with full control of his session, and anyone who has both his unlocked Mac and his Mac password. FileVault and good habits cover those.

### Guarantees

1. **No network access.**
   - App Sandbox is on, with no `com.apple.security.network.*` entitlements.
   - The code uses no URLSession, Network.framework or sockets.
   - A script checks the entitlements of the signed build.
   - Opening `obsidian://` links goes through NSWorkspace, which needs no network entitlement.
   - So do `mailto:` and `maps:` links, which each hold one address and nothing else. They open only when Drew asks. From then on that app has the address, and Maps looks it up online.
   - The only entitlements allowed are app-sandbox, `files.user-selected.read-write`, `files.bookmarks.app-scope`, and `keychain-access-groups` for Roster's own Keychain items, with Hardened Runtime on. Xcode's signing also adds the app and team identifiers, plus `get-task-allow` in Debug builds only.

2. **Encrypted at rest.**
   - The database is SQLCipher (AES-256), and its WAL file is encrypted too.
   - The file header is not plaintext SQLite.
   - Every backup is an encrypted copy.

3. **Key handling.**
   - **The key.** First launch generates a random 256-bit key with CryptoKit. SQLCipher uses it as a raw key (`x'…'`), so no passphrase-based key derivation is involved.
   - **Storage.** The key is kept in the data-protection Keychain as a generic password, with these settings:
     - access control `.userPresence` (Touch ID, falling back to the Mac password)
     - accessibility `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly`
     - not synchronizable, so it never reaches iCloud Keychain
   - **Recovery key.** During onboarding the same key is shown once, written in Crockford base32 as 13 groups of four, plus a checksum group of four so typos are caught. The checksum is the first 20 bits of SHA-256 over `roster-recovery-key-v1` followed by the key. Drew confirms he saved it by typing the last two groups, and he keeps it in his password manager.
   - **Recovering.** If the Keychain item is ever lost (a new Mac, a Keychain reset), the recovery key unlocks the database and is then stored in the Keychain again.
   - **Seeing it again.** "Show Recovery Key" in Settings requires a fresh Touch ID.
   - **In memory.** The key is held only while the app is unlocked, by a single owner object, and is overwritten on lock. SQLCipher's `cipher_memory_security` is on.

4. **Locking.**
   - **When it locks:**
     - on launch
     - after 5 minutes idle (adjustable), counting both no interaction while frontmost and time in the background
     - when the screen locks
     - when the display or the system sleeps
     - on fast user switching
     - on demand with ⇧⌘L
   - **What locking does:** it closes the database, drops the key, and replaces the content of every window and sheet with the lock screen.

5. **Screen-share protection.** This is a setting, on by default. Every window uses `sharingType = .none`, so the app appears blank in screen sharing, recordings and screenshots.

6. **No leaks through the OS.**
   - No Spotlight or CoreSpotlight indexing.
   - No NSUserActivity or Handoff donation.
   - No widgets and no Quick Look previews of data.
   - Nothing outside the app can reach in. There's no URL scheme, no App Intents or Shortcuts actions, no Services menu items and no AppleScript dictionary. Nothing outside Roster can open, query or point to a record.
   - Selected text gets out only by copying it. The text menu has Cut, Copy, Paste, and Paste and Match Style, and nothing else. There's no Services menu, and text fields refuse Services, Look Up and Force Click.
   - No analytics or crash-reporting SDKs.
   - Logging uses only `os.Logger`, and user data is never logged.

7. **Plaintext exports are deliberate.**
   - CSV, JSON and contact card exports require Touch ID and warn that the file is not encrypted.
   - When Drew copies the recovery key, the clipboard entry is marked concealed (`org.nspasteboard.ConcealedType`) and kept to this Mac, so Universal Clipboard doesn't send it to other devices. It is cleared after 90 seconds if it hasn't changed.

### What encryption can't fix
The safest note is the one that was never written. Roster is built to hold relationship context, such as what someone cares about and what they've committed to. It is not built to hold anything that could hurt someone if the file were ever opened, and no built-in field asks for sensitive personal details.

## 4. Data model

Everything is a **record** with a `kind`. Links, interactions and stances connect records. This keeps the "spreadsheet of entries" literal: there is one table, filtered by kind.

Record kinds are `person`, `org`, `campaign`, `event`, `place` and `issue`.

### Schema (reference DDL)

Claude Code may adjust types, but not what the tables and columns mean.

```sql
-- Every row in every table view
CREATE TABLE record (
  id             TEXT PRIMARY KEY,            -- UUID string
  kind           TEXT NOT NULL CHECK (kind IN ('person','org','campaign','event','place','issue')),
  name           TEXT NOT NULL,
  sortName       TEXT,                        -- e.g. "Lee, Jordan"; the UI falls back to name
  category       TEXT,                        -- org type, place type, event type… (suggested values per kind)
  status         TEXT,                        -- campaigns: active | paused | won | lost
  pronouns       TEXT,                        -- people
  email          TEXT,
  phone          TEXT,
  website        TEXT,
  address        TEXT,
  startsAt       TEXT,                        -- events: ISO-8601 datetime; campaigns: YYYY-MM-DD
  endsAt         TEXT,
  engagementRank INTEGER,                     -- people and orgs; see engagementLevel. NULL = no level; negative = adversarial (orgs only)
  followUpOn     TEXT,                        -- YYYY-MM-DD
  followUpNote   TEXT,
  notes          TEXT NOT NULL DEFAULT '',
  archivedAt     TEXT,                        -- soft delete
  createdAt      TEXT NOT NULL,
  updatedAt      TEXT NOT NULL
);

-- Editable ladders, one per kind that uses engagement (person, org).
-- Positive ranks are the engagement ladder. Negative ranks are the adversarial ladder (org only). 0 is never used.
CREATE TABLE engagementLevel (
  kind TEXT NOT NULL,
  rank INTEGER NOT NULL,
  name TEXT NOT NULL,
  PRIMARY KEY (kind, rank)
);

-- Labeled, directional link types
CREATE TABLE linkType (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,                  -- read from → to:  "Jordan · member of · Tenants United"
  inverseName TEXT NOT NULL,                  -- read to → from:  "Tenants United · members · Jordan"
  symmetric   INTEGER NOT NULL DEFAULT 0,     -- 1 means name == inverseName and direction is ignored
  fromKinds   TEXT,                           -- comma-separated list, or NULL for any kind
  toKinds     TEXT,
  sortOrder   INTEGER NOT NULL DEFAULT 0,
  builtIn     INTEGER NOT NULL DEFAULT 0,
  hidden      INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE link (
  id        TEXT PRIMARY KEY,
  fromId    TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  typeId    TEXT NOT NULL REFERENCES linkType(id) ON DELETE RESTRICT,
  toId      TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  role      TEXT,                             -- "co-chair", "treasurer"…
  isCurrent INTEGER NOT NULL DEFAULT 1,
  startedOn TEXT,
  endedOn   TEXT,
  note      TEXT,
  createdAt TEXT NOT NULL,
  CHECK (fromId <> toId)
);

-- Activity log: 1:1s, calls, meetings…
CREATE TABLE interaction (
  id         TEXT PRIMARY KEY,
  type       TEXT NOT NULL,                   -- oneOnOne | call | text | email | meeting | event | canvass | note | other
  occurredAt TEXT NOT NULL,
  summary    TEXT NOT NULL,
  body       TEXT NOT NULL DEFAULT '',
  createdAt  TEXT NOT NULL,
  updatedAt  TEXT NOT NULL
);

CREATE TABLE interactionParticipant (
  interactionId TEXT NOT NULL REFERENCES interaction(id) ON DELETE CASCADE,
  recordId      TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  PRIMARY KEY (interactionId, recordId)
);

-- Spectrum of allies, per issue, with history: changing a stance appends a row
CREATE TABLE stance (
  id         TEXT PRIMARY KEY,
  recordId   TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,  -- a person or org
  issueId    TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,  -- a record of kind 'issue'
  level      INTEGER NOT NULL CHECK (level BETWEEN -2 AND 2),
  note       TEXT,
  recordedOn TEXT NOT NULL,                   -- YYYY-MM-DD
  createdAt  TEXT NOT NULL
);

CREATE TABLE tag (
  id    TEXT PRIMARY KEY,
  name  TEXT NOT NULL UNIQUE COLLATE NOCASE,
  color TEXT
);

CREATE TABLE recordTag (
  recordId TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  tagId    TEXT NOT NULL REFERENCES tag(id) ON DELETE CASCADE,
  PRIMARY KEY (recordId, tagId)
);

-- Columns Drew defines himself
CREATE TABLE fieldDefinition (
  id        TEXT PRIMARY KEY,
  kind      TEXT NOT NULL,                    -- the record kind this column belongs to
  name      TEXT NOT NULL,
  type      TEXT NOT NULL,                    -- text | longText | number | date | checkbox | choice | multiChoice | url
  options   TEXT,                             -- JSON array of options for choice types
  sortOrder INTEGER NOT NULL DEFAULT 0,
  UNIQUE (kind, name)
);

CREATE TABLE fieldValue (
  recordId TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  fieldId  TEXT NOT NULL REFERENCES fieldDefinition(id) ON DELETE CASCADE,
  value    TEXT NOT NULL,                     -- canonical text: ISO date, decimal number, "1"/"0", JSON array for multiChoice
  PRIMARY KEY (recordId, fieldId)
);

-- Links to notes in Drew's Obsidian vault (file paths only, never note contents)
CREATE TABLE wikiLink (
  id           TEXT PRIMARY KEY,
  recordId     TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  vaultName    TEXT NOT NULL,
  relativePath TEXT NOT NULL,                 -- e.g. "People/Jordan Lee.md"
  createdAt    TEXT NOT NULL,
  UNIQUE (recordId, vaultName, relativePath)
);

-- How each list's columns are arranged. It's here and not in UserDefaults because column names can be private
CREATE TABLE tableLayout (
  list   TEXT PRIMARY KEY,                    -- a record kind, "followUps", "goingCold", "recent", "archive" or "tag"
  layout TEXT NOT NULL                        -- JSON: columns in order, with widths and which ones show, and the sort
);

-- What's half done in Quick Log, Set Stance or Set Follow-up when Roster locks. Saving or canceling empties it
CREATE TABLE draft (
  kind     TEXT PRIMARY KEY,                  -- "log", "stance" or "followUp"
  contents TEXT NOT NULL                      -- JSON
);

-- Records Drew said aren't the same, so Find Duplicates… doesn't offer them together again (M6)
CREATE TABLE notDuplicate (
  firstId  TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  secondId TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
  PRIMARY KEY (firstId, secondId),
  CHECK (firstId < secondId)
);
```

**Full-text search.** An FTS5 table `searchIndex` covers:
- record `name`, `sortName`, `email` and `notes`
- custom-field values of type text and longText
- interaction `summary` and `body`

Triggers keep it current. A helper table, `searchEntry`, gives each indexed item a stable number, so editing a record finds its index entry without scanning the whole index. There is a "Rebuild search index" command in the debug menu.

**Indexes** on:
- `link(fromId)` and `link(toId)`
- `interactionParticipant(recordId)`
- `stance(recordId, issueId, recordedOn)`
- `record(kind, archivedAt)` and `record(followUpOn)`
- every other column that points to another table, so deleting doesn't read whole tables

**Derived values.** These are computed by queries or views, never stored:
- `lastContactAt` is the latest `interaction.occurredAt` among the interactions a record took part in, not counting the type "Note". Writing a note about someone isn't talking to them.
- `currentStance(record, issue)` is the latest `stance` row, ordered by (`recordedOn`, `createdAt`). With no row, the stance is "Unknown". It's worked out in memory, which took half the time it did in SQL.
- `isOverdue` is true when `followUpOn` is before today.

**Deleting.**
- Archiving is the normal way to delete, and it can be undone.
- "Delete forever" happens only from the Archive.
- Its confirmation says what goes with the record: links, stances, values in Drew's own columns and linked notes.
- Interactions stay if they still have other participants. Interactions where this record is the only participant are listed in the confirmation and deleted with it.

### Seed data

**Ladders** (Drew can rename, add or remove levels, up to 7 on each ladder):
- People: 1 Contact · 2 Supporter · 3 Volunteer · 4 Leader · 5 Core
- Orgs: 1 Aware · 2 Friendly · 3 Partner · 4 Coalition member · 5 Core partner
- Orgs, adversarial: −1 Wary · −2 Unfriendly · −3 Adversary · −4 Opposing coalition · −5 Lead adversary

An org holds one spot across its two ladders: a level on one side, or no level yet. An org that's a partner on one issue and an opponent on another is shown by its stances, not by two levels. People have only the engagement ladder.

Changing a ladder never changes which level a record is on, except the records on a level that's removed:

- Levels are always numbered 1, 2, 3… or −1, −2, −3…, so adding or removing one renumbers the levels past it and their records together. `updatedAt` stays, because nobody edited those records.
- Removing a level that's in use asks where its records go: another level on the same ladder, or no level. It starts on the next level down.
- The people and org ladders keep at least one level. The adversarial ladder can be emptied.
- No two levels of a kind share a name, orgs' two ladders included, because one menu lists both.
- The Going Cold setting stays on its level. If that level is removed, it moves to the next one up, or to the top one. A list that was filtered by it isn't filtered anymore.

**Drew's own columns** (custom fields)

| type | in the table | sorts |
|---|---|---|
| Text, Web Address | typed in place | by the alphabet |
| Long Text | typed in a popover | by the alphabet |
| Number | typed in place, on the right | by size |
| Date | a calendar (in the detail column it can be typed too) | by date |
| Checkbox | a double-click ticks it | ticked first |
| Choice | a menu | in the order Drew put the choices in |
| Multiple Choices | a list of checkboxes | in that order, by the first one ticked, then the next |

- A column belongs to one kind of record. Two columns of a kind can't share a name, and neither can one of Drew's and one of Roster's.
- The type can't change once the column is made, except between Text and Long Text.
- Choices can be added, renamed, reordered and removed. Records keep a choice's ID, so renaming one doesn't touch them. Removing one that's in use asks first.
- Deleting a column asks first, says how many records have something in it, and can't be undone. Older backups still have it. It leaves none of its words in the search index.
- An unticked checkbox is the same as a blank one. In every other type, blanks sort last, both ways.
- Numbers and dates are typed and shown the way the Mac's region writes them, with nothing between thousands, so 1987 stays 1987. Something that isn't a number or a date isn't saved: the old value comes back, with a line that says why.
- A web address is plain text, like Website. Roster doesn't open web pages.
- Names of columns and choices are private. They're never in the menu bar, a window title or the name of an undo step.

**Stance scale.** This is fixed and follows the spectrum of allies:

| level | label |
|---|---|
| +2 | Active ally |
| +1 | Ally |
| 0 | Neutral |
| −1 | Opponent |
| −2 | Active opponent |
| *(no row)* | Unknown |

- People and orgs have stances, and each is on one issue. Changing one adds to the history and never replaces anything.
- A stance has a day and an optional note. It can't be dated after today. One with an older date goes into the history, and the newest date stays current.
- Setting the stance someone already has does nothing, unless there's a note.
- A stance can be deleted from the history, after a question, to fix a slip. ⌘Z brings it back. Deleting the only one makes it Unknown again, and nothing else does.
- Issue names are private, like column names: never in the menu bar, a window title or the name of an undo step.

**Links.**
- The same two records can have several links of different types, but not two current ones that read the same. A past link doesn't count, so someone can rejoin.
- A link is past when its end date is before today, or when Drew turns off "Current".

**Built-in link types.** Drew can rename and hide them, but not delete them, because Quick Log, the Spectrum view and contact cards need some of them. Drew can also add link types, and delete those when no link uses them, past links included. Two types can't read the same if they could be offered for the same kinds of records. So Drew can add "member of" from org to org, even though the built-in one is only for people. A type that reads the same from both sides has to be marked that way.

| name | inverse name | from → to |
|---|---|---|
| member of | members | person → org |
| works at | staff | person → org |
| leads | led by | person → org, campaign |
| knows | knows *(symmetric)* | person ↔ person |
| introduced | introduced by | person → person |
| coalition partner | coalition partner *(symmetric)* | org ↔ org |
| chapter of | chapters | org → org |
| involved in | involves | person, org → campaign |
| targets | targeted by | campaign → person, org |
| attended | attendees | person → event |
| hosted | hosted by | person, org → event |
| part of | includes | event → campaign |
| about | addressed by | campaign, event → issue |
| represents | represented by | person → place |
| based in | home to | person, org, event → place |
| related to | related to *(symmetric)* | any ↔ any |

**Suggested categories.** These are suggestions only; any text is allowed.
- Org: nonprofit, union, faith community, mutual aid, tenant group, government body, business, school, coalition, media
- Place: supervisorial district, council district, school district, neighborhood, city
- Event: meeting, action, hearing, training, fundraiser, social
- Campaign status: active, paused, won, lost

## 5. Interface

The main window is a three-column `NavigationSplitView`.

### Sidebar
- **Records:** People, Orgs, Campaigns, Events, Places, Issues, each with a count.
- **Lists:**
  - Follow-ups, with a badge showing the overdue count
  - Going Cold
  - Recently Touched
  - Archive
- **Tags**

### Content column: the table
This column is the spreadsheet.

- **Table.** An AppKit `NSTableView` for each kind, with multi-select. SwiftUI's `Table` was too slow with 10,000 rows.
- **Columns.**
  - the built-in fields that apply to the kind
  - Last contact, Follow-up, Engagement and Tags
  - every column Drew has made. A new one shows at the end right away. The list shows first, and Drew's columns fill in right after.
  - optional stance columns for people and orgs, one for each issue. They're picked from the header menu (Stance on an Issue) or in Edit Columns…, and they sort from Active opponent to Active ally or the other way, with Unknown last both ways.
- **Making columns.** **New Column…** and **Edit Columns…** are in the Records menu and in the menu from right-clicking the header. That header menu also shows and hides columns. View → Columns has only Roster's own, because the menu bar can't be hidden from a screen share.
- **Sorting and layout.** Any column can be sorted, by clicking its heading or with View → Sort…. For orgs, Engagement sorts from Lead adversary to Core partner, with orgs that have no level between the two sides. Which columns show, their order and their widths are remembered per kind, in the encrypted database. The Archive and each smart list have a layout of their own, and all tags share one. In Last Contact, never contacted sorts as the longest ago.
- **Editing in place.**
  - Return or a double-click edits a text cell.
  - Tab moves to the next cell, and Esc cancels.
  - Choice, date and tag cells open pickers, and so do several choices and long text.
  - While a cell is being edited, rows stay where they are.
- **Undo.** ⌘Z undoes edits (in Drew's columns too), engagement, stances, tag and link changes, archiving, log entries and follow-ups. Changes to the columns themselves aren't undone. In text, deleting is a step of its own, so ⌘Z after it brings back what was deleted. Locking empties the undo history, and so do deleting forever, adding or removing a ladder level, and deleting a column.
- **Filter bar** above the table:
  - text search (FTS)
  - tag
  - engagement at or above a level
  - for orgs, opposition at or above a level ("Adversary or stronger")
  - stance on an issue, in Filter…: tick any of the five, and Unknown. Each issue has its own filter
  - has an overdue follow-up (also in the View menu)
  - include archived (also in the View menu). Archived records are grayer, with a small box at the end of the name.
  - **Filter…** (also in the View menu), for Drew's columns, engagement and tags: choose a column, then what it has. Choices and checkboxes filter by value, and any column by blank or not blank. Each column has one filter, and they add up. Each one on Drew's columns shows under the search field, with a button that takes it off. Number and date ranges can come later.
- **Bulk actions** for the selected rows, in the context menu and the Records menu:
  - Add tag
  - Link to… If some are already linked that way, they stay as they are and the rest are linked.
  - Set engagement (for orgs, the menu lists both ladders)
  - Set Stance…: an issue, a level, a day and a note. It starts on the issue that was used last, and says where everyone stands now. **New Issue…** makes one along with the stance, and ⌘Z takes back both. If an issue has that name already, it uses that one.
  - Log interaction with selected
  - Write Email… and Open in Maps, only when one record is selected and it has an address (see the detail column)
  - Set Follow-up…, and Follow-up Done
  - Archive
- **Status and dates** are also in the Records menu (Set Status…, Set Dates…), because macOS skips those controls in the detail column when Tab is pressed, unless Keyboard Navigation is on in System Settings.
- **Empty lists.** Each one says what goes in it and how to add it. The first People list also has **New Person**, **Import CSV…** and **Import vCards…** buttons, and teaches the three main shortcuts (⌘N, ⌘L, ⌘K).

### Detail column (the selected record)
- **Header:**
  - name and kind icon
  - engagement chip; adversarial levels use their own color and always show the level's name
  - follow-up chip, red when overdue
  - last contact, or "Never contacted" for people and orgs
- **Follow-up.** Its date, its note and **Done**. Without one, **Set Follow-up…**.
- **Fields.** Built-in fields, and then all of Drew's columns for the kind, edited in place. Space ticks a checkbox.
- **Email and address.** An envelope next to Email starts an email in the email app, and a map next to Address opens Apple Maps. They're there only if there's one email address, or any address. The link holds that and nothing else. Neither is logged, because Drew may not send it or go.
- **Links.**
  - Grouped by label as read from this record, for example "member of: Tenants United (co-chair)".
  - Current links come first, and past ones are collapsed.
  - Records that share a name get a second line: email, or else category, tags or phone.
  - A group with more than 20 shows the first 20, and Show All.
  - Clicking a link opens that record. View → Back (⌘[) returns to the list Drew came from, with its search, filters and selection. Forward is ⌘].
  - **+ Link** opens the Link sheet:
    - type-ahead search across all records that aren't archived, with the same second line
    - link type, filtered to the types valid for the two kinds
    - optional role and dates
    - an inline "Create '‹text›' as new person/org/…"
  - Right-clicking a link offers Edit Link… (role, dates, note, current) and Remove Link. Records → Edit Links… does the same from the keyboard.
- **Stances** (people and orgs). One row per issue with the current level, as a menu that changes it, and since when. A disclosure shows its history. **+ Stance** adds one. Right-clicking one in the history offers Delete from History…, which asks first. Records → Edit Stances… does the same from the keyboard.
- **Activity.** Interactions, newest first.
  - Each shows its summary, date, type and who else was there. The first 20 show, and Show All.
  - Clicking one opens its notes below it. Clicking a name opens that record.
  - **+ Log** opens Quick Log with this record filled in.
  - Right-clicking one offers Edit Entry… and Delete Entry…. Deleting asks first, because it goes from everyone who was in it. Records → Edit Activity… does the same from the keyboard.
- **Wiki.** Linked Obsidian notes, by title, with their folders. Clicking one opens it in Obsidian, and broken links are flagged with a "Relink…" button. **+ Link Note** adds one. Records → Edit Linked Notes… opens, relinks and removes them from the keyboard.
- **Notes.** Free text.
- **Kind-specific detail:**
  - Issue records show how many people and orgs are at each stance, how many are Unknown, and **Open Spectrum**, in place of the Stances section.
  - Event records show attendees prominently.

### Quick Log (⌘L)
A sheet for logging an interaction from anywhere in the app.

- Summary (focused first), type (defaults to 1:1), date and time (defaults to now). A blank summary is saved as the type's name. The date can't be after today, since follow-ups are for the future.
- A participants token field, with type-ahead over all records. The current selection is filled in. Typing a name that isn't in Roster offers to create the record, and it's created only when the entry is saved.
- Body text.
- "Set a follow-up," with a date and note, applied to some or all participants. It starts with every person ticked, or everyone if there are no people. If someone already has a follow-up, their row says which date it replaces.
- When an event record is a participant, a checkbox: "Add people as attendees" (creates `attended` links).
- ⌘Return saves. Canceling asks first only if something was typed.
- If Roster locks or quits first, what was typed is kept (after Done, the follow-up's note too) in the encrypted database, and Quick Log opens with it at the next unlock. Set Stance and Set Follow-up do the same.

**Logging an email** (File → Log an Email…, or drop an `.eml` file on the window)
- Quick Log opens with the type, the email's date and time, its subject as the summary, and everyone it's from or to who's in Roster. They're found by their email, or by one under "Other contact info" in their notes.
- Roster reads only the top of the file and stops at the first blank line, so it never reads the message or its attachments. The sheet says so. A file comes in 4 KB at a time, so the start of the message can be loaded along with the end of the top. It's cut off without being looked at.
- If Roster can't tell when the email was sent, the entry starts with the time now, and the sheet says so. A time zone it doesn't know counts, because a guess would be wrong by hours.
- Whoever isn't in Roster is listed with an **Add** button, and adding them keeps their address. "Example, Jordan" is added as Jordan Example. Nobody is added unless Drew clicks.
- If more than one record has an address, or only an archived one does, the sheet lists them and Drew chooses. If the email gives someone a name that has no word in common with the record's, the record is still filled in, and the other name is listed too, since two people can share an address.
- Nothing is saved until **Log**. ⌘Z takes back the entry and anyone it added.
- It's one email at a time. If an entry is already open, Roster says to finish that one first.
- A message can't be dragged straight out of an email app. Roster says to save it as a file first.

### Jump / Link palette (⌘K)
- Fuzzy search for any record by name, or by the start of an email address. Archived records are found too.
- Return opens the record.
- ⌥Return links it to the selected records, after asking for the link type.

### Spectrum view (for an issue)
- It takes the table's place in the middle of the window. It opens from **Open Spectrum** in the issue's detail column, from its right-click menu, or with View → Spectrum while the issue is selected. Back returns to the list.
- Five columns, from Active opponent to Active ally, plus an **Unknown** tray underneath. The tray holds people and orgs with a current link to the issue, or to a campaign or event that's `about` it, and no stance yet. Past links don't count. Archived records are left out.
- People and orgs appear as chips. Clicking one shows its record on the right. ⌘-click and ⇧-click choose several. Two with the same name get a second line.
- Dragging a chip to another column records a new stance dated today, and dragging one of several chosen chips moves them all. The old stance stays in the history, and ⌘Z takes the new one back. Dropping on Unknown, outside the columns or where they already are does nothing. Esc cancels.
- Dragging never uses macOS's drag and drop, which would put names where other apps can read them.
- From the keyboard, the arrow keys move between chips, ⇧ extends, and Return opens Set Stance… for this issue. Right-clicking a chip offers the five stances too.
- Filters: people or orgs, tag, and the search field.
- It uses a diverging color scale and always shows text labels, so meaning never depends on color alone.

### Smart lists
- **Follow-ups.** Records with `followUpOn` today or within the next 7 days, plus everything overdue, soonest first. "Done" clears the date and the note, then opens Quick Log with that record filled in and the note as the summary. Its other button says **Don't Log**. With several records selected, Done only clears them.
- **Going Cold.** People at Volunteer or above (adjustable) with no contact in 90 days (adjustable), or none ever, longest ago first.
- **Recently Touched.** Records edited or contacted in the last 14 days, newest first.
- None of them has anything from the Archive. They catch up when the day changes.

### Merging records (M6)
Only Drew starts a merge. Nothing is ever merged automatically, by an import or anything else.
- **Merge…** (Records menu and right-click) works on 2 to 10 selected records of one kind. Records in the Archive have to be restored first.
- The sheet asks which record to keep. It starts on the one with the most filled in, or the oldest if that's a tie. It lists only the fields where they disagree, each with a pop-up that starts on the kept record's value, and says what comes along and that the others go to the Archive.
- What happens to everything:

  | | |
  |---|---|
  | A field only one of them has | is filled in |
  | Name, email, phone, website or address that wasn't chosen | goes into the notes, under "Also known as" or "Other contact info" |
  | Any other value that wasn't chosen | stays on the record in the Archive. If it was the kept record's own, it goes into the notes under "Replaced in a merge", because that record isn't in the Archive |
  | Notes | are joined, the kept record's first. The same text isn't repeated |
  | Tags, several-choice columns | all of them |
  | Checkboxes | ticked if any was |
  | Links | move. Two that would read the same become one, with blanks filled in, and a second role goes in the link's note |
  | A link between the merged records | goes away, and the sheet says so |
  | Log entries | move. One they were both in lists the person once |
  | Stances | move with their whole history, and the latest one is current. An exact repeat is kept once |
  | Links to wiki notes | move |
  | Not the Same | whoever isn't the same as one of them isn't the same as the kept one either |
  | "Added" date | the earliest |

- The others go to the Archive with their own fields, so a wrong merge can still be looked up.
- Merging issues moves everyone's stances to the kept one, and the stance columns, sorts and filters follow.
- ⌘Z undoes a merge in one step, until Roster locks. Notes typed just before are a step of their own.

**Find Duplicates…** (Records menu) lists groups of one kind that may be the same, the surest first, and says why: the same email; the same phone number, however it's typed; the same name, also as "Lee, Jordan", ignoring accents, capitals and punctuation; or, for people, a similar name (the same last name, and one first name starts the other, or only a middle name differs), offered two at a time.
- Emails and phones under "Other contact info" in the notes count too, so a third source still matches after two have been merged. An email or phone shared by more than 10 records doesn't count, since it's an office's main line or a family's address. Nicknames like Bob and Robert aren't matched. The Archive is left out.
- **Merge…** opens the Merge sheet for a group, and comes back to the list after. **Not the Same** is remembered, and ⌘Z undoes it. Two records Drew said aren't the same are never in one group, even when a third looks like both. The third is offered with one of them, and with the next if that isn't the same either.
- It only makes a list. Nothing changes until Drew merges a group or says it isn't the same.

### Keyboard shortcuts

| Keys | Action |
|---|---|
| ⌘N | New record of the current kind |
| ⇧⌘N | New record of any kind… |
| ⌘L | Log interaction |
| ⌘K | Jump / link palette |
| ⌘[, ⌘] | Back, forward |
| ⌘F | Focus search |
| ⌘1 … ⌘6 | People, Orgs, Campaigns, Events, Places, Issues |
| ⌘⌫ | Archive (while typing, it deletes to the start of the line) |
| ⌘Z, ⇧⌘Z | Undo, redo |
| ⇧⌘L | Lock |
| ⌘, | Settings |

### Welcome
Three short points before **Continue**: everything is encrypted and Touch ID opens it, Roster can't go online, and the recovery key is the only spare. The next screen shows the key, and says where to keep it (a password manager, or paper somewhere safe) and where not to (only on this Mac, or in a photo or screenshot). "Restore from Backup…" is there too.

### Lock screen
The app icon, an "Unlock with Touch ID" button that prompts automatically when the screen appears, and "Use Recovery Key…". If the database can't be opened, it says so and offers "Restore from Backup…".

### Settings
- **Security:** idle timeout, screen-share protection, Show Recovery Key.
- **Lists:** the going-cold thresholds.
- **Ladders:** the people ladder and both org ladders, strongest at the top, with how many records are on each level. Names are edited in place, and levels can be added anywhere or removed (§4).
- **Link Types:** add, rename or hide, and delete the ones Drew added that no link uses.
- **Columns:** every column Drew has made, for each kind: add, rename, reorder, show or hide, and delete. Their order here is their order in the detail column. Records → Edit Columns… opens the same list.
- **Obsidian:** the vault folder: choose it, choose another, or stop using it.
- **Backups:** when the last one was made, how many days to keep, Back Up Now (also in the File menu), Show in Finder, Export Encrypted Backup…, Restore from Backup….

### Look and feel
- Standard macOS 26 controls and materials, with no custom window chrome.
- Dense, readable tables at spreadsheet density.
- Light and dark mode.
- Full keyboard navigation.
- VoiceOver gets a name for every control, and in words whatever a color shows.
- With Increase Contrast on, chips have black or white words and a colored edge. With Differentiate Without Color on, an opposing level's chip says "adversarial". Roster has no animations of its own.

## 6. Obsidian integration

**Setup.** In Settings → Obsidian, Drew picks his vault folder once. If it has no `.obsidian` folder in it, Obsidian has never opened it, so Roster asks before using it. It is stored as an app-scoped security bookmark that only allows reading. The vault name is the folder name, which is how Obsidian names vaults. If the folder is renamed or moved, the bookmark follows it. If no vault is chosen yet, the Link Note sheet asks for it.

**Linking a record to a note** (+ Link Note in the Wiki section):
- Type-ahead over the `.md` file names in the vault, searched recursively, skipping `.obsidian/` and `.trash/`.
- Results show the title (the file name without `.md`) and its folder. Titles that match come before notes that only match with their folder. Notes the record already has aren't offered.
- Clicking a linked note opens `obsidian://open?vault=‹vault›&file=‹relative path›`, URL-encoded.
- Obsidian can't open a note from a link if there's a `#` in its name or its folder's name: it cuts the name there, even when the `#` is encoded. Roster says so and opens nothing, because Obsidian could open a different note.
- If the file has moved or been renamed, the link shows as broken and offers "Relink…", which starts with the old name typed in. Roster looks when the record opens, when Drew comes back to Roster, and again before opening a note.
- If the vault itself can't be found, or none is chosen, Roster says that and calls no note broken.
- Links are matched to the vault by path, so renaming the vault's folder breaks nothing.

**One way only.** Links go from Roster to the wiki, never back. Drew may publish the wiki to crowdsource information, so Roster treats the vault as public:
- Roster reads file names only and never reads note contents.
- Roster never writes to the vault. It also offers no way to copy a link, name or ID that points back into the CRM.
- Roster registers no URL scheme, so nothing in the wiki, or anywhere else, can open or point to a record.
- The list of notes each record links to is stored only in the encrypted database.

## 7. Getting data in and out

**CSV import** (File → Import CSV…, or drop a `.csv` file on the window)
- Handles exports from Excel, Numbers and Google Sheets: UTF-8 with or without a BOM (a bad byte only spoils its own character), UTF-16 and Windows-1252; quoted fields and line breaks inside fields; commas, semicolons or tabs between cells, and Excel's `sep=` line. Up to 50,000 rows or 50 MB at a time.
- A file Roster can't read says what to do instead: an Excel or Numbers file is saved as CSV first, a quote that never closes names its line, and several files at once are imported one by one.
- Steps:
  1. Choose the record kind. It starts as the kind showing.
  2. Map each column. "The first row has headings" starts unticked if that row looks like a person: it has an email, phone number or web address in it, or a date with no heading that Roster knows beside it. Then that row is imported too, and Roster goes by what's in the columns. A file with only one row is imported, unless the row has a heading that Roster knows. Otherwise it guesses from the heading, and from the values when the heading says nothing. A column can become:
     - a built-in field, or for people a first or last name (joined into the name, with "Last, First" as the sort name). Google puts several emails, phones, websites or addresses in one cell with `:::` between them: the first goes in the field and the rest under "Other contact info"
     - the notes
     - an existing custom field
     - a new custom field, typed from its values, with the choices the file has
     - tags (commas or semicolons between them)
     - **a linked record**, which finds or creates records of a chosen kind and links them with a chosen link type (for example, an "Organization" column becomes orgs linked as "member of"), and a role column for those links. A role in a row that links to nobody goes in the notes with its heading. A name that's in Roster links to that record; otherwise a name that's a row of the same file links to that row. Nothing links to itself.
     - ignore. Roster only starts a column with values there if it says what kind of email or phone the one beside it is, or repeats part of an address. Columns with nothing in them aren't listed
  3. Preview, with duplicate detection: email match first, then phone, then an exact name match within the kind, then a similar name. A row can look like a record in Roster or an earlier row of the file, and the rows that do are listed first. Each row is Create or Skip, and Skip All That Look Alike skips them all at once. An import only adds records: it never merges or changes one that's there, and never makes two rows one. Drew merges afterwards, with Find Duplicates… (§5).
     - A linked name that two records have asks which one. The oldest is chosen until Drew picks.
     - "Tag everyone" gives every new record a tag.
     - A value that doesn't fit its column (a date that isn't one, a level the ladder doesn't have) goes in the notes with its heading, so nothing in the file is lost.
  4. Import, after today's backup. If the backup fails, nothing is imported. It's all one transaction, saved while the window keeps working, with a progress bar. Stop, or locking Roster, saves nothing.
  5. The end says how many records were added and how many of them look like someone, offers Find Duplicates…, and says the file itself isn't encrypted.
- ⌘Z right after an import deletes the records it made, for good and not into the Archive, along with the tags, columns and linked records it made. Redo brings them back.

**Exports**
- **File → Export List as CSV…** writes the list that's showing: the columns that show, in their order, and the rows as they're filtered and sorted (the Archive too, when Include Archived is on). The Spectrum has no columns, so it has no list to export.
  - The file is UTF-8 with a byte order mark, commas between cells and Windows line endings, which Excel, Numbers and Google Sheets all read.
  - Values are written so spreadsheets and Roster's own import read them: days as YYYY-MM-DD, times as YYYY-MM-DD HH:MM in the Mac's time zone, levels, stances and choices by name, several choices with semicolons between them, tags with commas, and a ticked checkbox as Yes.
  - A cell that a spreadsheet would run as a formula gets an apostrophe in front: one that starts with =, @, a tab, or a + or − that isn't a phone number or a number. Importing takes the apostrophe off again, so an exported list imports back the same.
- **File → Export Everything as JSON…** writes every row of every table, the Archive too. Drafts, list layouts and the search tables are left out. Roster can't read it back in: the encrypted backup is how to move Roster to another Mac.
- vCard (see below).
- Every export is plaintext, so each one needs Touch ID and shows a warning (§3).
  - The file goes only where Drew chooses, written straight into it, with no temporary file. The suggested file name has no names in it.
  - Locking cancels an export, and nothing is written. If a new file can't be finished, the part that was written is deleted.

**vCard import** *(M6)* **and export** *(M7)*

*Import* (File → Import vCards…, or drop `.vcf` files on the window)
- Roster reads vCards itself. Apple's reader stops at the first damaged card without saying so and drops the categories. A damaged card (one that starts and never ends) is skipped and counted, and never stops the others.
- Reads one or more `.vcf` files at once, each holding one contact or many, in vCard 2.1, 3.0 or 4.0: folded lines, escaped commas and semicolons, quoted-printable text, and UTF-8, UTF-16 or an older character set. Up to 50,000 cards or 500 MB at a time. Photos are skipped as they're read. Cards and spreadsheets are imported separately.
- An export from Contacts.app works (select contacts, then File → Export → Export vCard…). That means Roster never needs permission to read Drew's address book.
- The first step says how many cards there are and how many are damaged, and asks which link type joins people to their company. It starts as "works at", and offers the link types from people to orgs that aren't hidden.
- Field mapping:

  | vCard | Roster |
  |---|---|
  | FN / N | `name` (from N's parts, or the email, when there's no FN); `sortName` as "Family, Given" |
  | the preferred EMAIL, TEL, URL, ADR | `email`, `phone`, `website`, `address` |
  | the others | added to notes under "Other contact info" |
  | ORG (+ TITLE) | an org record, found or created, linked with the chosen link type; TITLE becomes the role of the link to the first org. If every link type from people to orgs is hidden, "Company:" and "Title:" go in the notes instead |
  | a company's own card (KIND:org, "show as company" in Contacts, or a card with only an org name) | an org named after the company. A person's name on it goes in the notes as "Contact:", and TITLE as "Title:" |
  | CATEGORIES | tags, except Google's own "myContacts" and "starred" |
  | NOTE | added to notes |
  | PHOTO, BDAY, NICKNAME, departments, social media and chat names, related people, labels like "mobile", everything else | ignored. The first step says so |

- Preview, duplicate handling, saving, Stop, locking and ⌘Z work the same as CSV, with the same look-alike rules and Create or Skip for each card.

*Export* (File → Export vCards…, for the selected people or the current People view)
- Writes one `.vcf` file in vCard 3.0, which works best with Contacts and phones. Only people get a card: if other records are selected too, the sheet says how many are left out. With nothing selected, it's everyone in the People list as it's filtered and sorted, and no other list exports everyone.
- Each card includes name, email, phone, website, address, and the current org and role. The org comes from a current "works at" link, or "member of" if there isn't one. If there are several, it's the one that's first in the person's links.
- Contacts shows a name from its parts, so together they're always the whole name. `sortName` only says which words of the name are the family name. If it doesn't, that's the last word (not "Jr." or an emoji). What's typed in `sortName` never goes in the card.
- Notes are left out unless Drew ticks "Include notes", which starts off every time and says that notes can be private. Tags, engagement, stances, follow-ups, custom fields and activity are never included. A vCard is something you hand to other people or apps, and those fields are Drew's private assessments.

**Encrypted backups**
- **Automatic.** On every lock or quit, if anything changed, GRDB's backup API writes an encrypted copy into the app container at `Backups/roster-YYYY-MM-DD.rosterbackup`. It replaces the one from earlier that day. The last 14 days Roster was used are kept (7, 30 or 90 in Settings).
  - Each copy is checked in full before it replaces an older one, so a damaged database never replaces a good backup.
  - A failed backup never stops Roster from locking. The next unlock shows a warning.
- **Export Encrypted Backup…** Saves a copy anywhere Drew chooses. It uses the same key, so the recovery key opens it.
- **Restore from Backup…**
  1. Checks that the backup opens, using the current key or a recovery key entered for it.
  2. Saves a safety backup of the current database. The newest 3 of these are kept, and trying several backups in a row makes only one. If the database is damaged, it's set aside as it is.
  3. Swaps the backup in.
- **A backup with another key** (an old vault, another Mac) needs its own recovery key, which is Roster's key from then on. What was in Roster, and its older backups, move to `Set Aside/`. Only the old recovery key opens those, and the question says so.
- **Where restoring works.** In Settings and the File menu, and also from the lock, recovery and welcome screens, because that's where Drew would be if the database were damaged or missing. It always takes Touch ID or the recovery key.
- **Delete Forever doesn't reach into older backups.** The confirmation says so. They're replaced as new ones are made, and Show in Finder lets Drew delete them sooner. Roster never deletes what's in `Set Aside/`.
- **Moving to a new Mac.** Copy a backup over and unlock it with the recovery key.

## 8. Platform and stack

- **Platform.** macOS 26 (Tahoe) and later, built with Xcode 26 or later in the Swift 6 language mode.
- **UI.** SwiftUI with Observation. AppKit only where SwiftUI can't do the job.
- **Database.** GRDB.swift 7.x built against SQLCipher, using the official `SQLCipher.swift` package. Using SQLCipher with GRDB through SPM requires a GRDB fork whose `Package.swift` is edited as described in its "GRDB+SQLCipher" comments. That fork is vendored at `Vendor/GRDB.swift`.
- **Apple frameworks.** LocalAuthentication, Security (Keychain) and CryptoKit.
- **Project structure.**
  - XcodeGen generates the Xcode project from `project.yml`.
  - All non-UI logic lives in a local `RosterKit` package.
  - Tests use Swift Testing.
- **No other third-party dependencies.**
- **Bundle IDs.**
  - Release: `io.github.drewsiegler.roster`
  - Debug: `io.github.drewsiegler.roster.debug`, which has its own sandbox container and Keychain item, so development never touches real data.
- **Signing.** Drew's Apple Development team signs the app. The data-protection Keychain requires this.
- **Drew's real copy.** A Release build installed to `/Applications` by `scripts/install.sh`.

## 9. Milestones

Each milestone ends with its acceptance criteria demonstrated, `swift test` passing, the app building, and `scripts/check-entitlements.sh` passing.

### M0: Skeleton and encrypted store
- [x] XcodeGen project, app target, `RosterKit` package and vendored GRDB with SQLCipher (`Vendor/README.md` records the pinned versions)
- [x] Entitlements set up, and the scripts written: `build.sh`, `test.sh`, `check-entitlements.sh`, `install.sh`
- [x] Debug and Release configurations with separate bundle IDs
- **Accept:**
  - The app launches.
  - A test proves the database file doesn't start with `SQLite format 3`, doesn't contain a known marker string inserted into it, and won't open without the key.
  - `PRAGMA cipher_version` returns a version.
  - FTS5 availability is checked, and the result is written into `Vendor/README.md`.
  - The entitlements check passes, including its check that the app declares no URL schemes.

### M1: Vault and lock
- [x] Onboarding that generates the key, shows the recovery key and confirms it was saved
- [x] `KeyStore` backed by the Keychain with `.userPresence`, plus an in-memory version for tests
- [x] Lock screen, every lock trigger, wiping the key on lock
- [x] Unlocking with the recovery key, which then stores the key in the Keychain again
- [x] Screen-share protection on every window
- **Accept:**
  - A fresh install goes through onboarding, then unlocks with Touch ID.
  - After deleting the Keychain item (from the debug menu), the recovery key unlocks the app and the key is stored again.
  - Locking the screen and the idle timer both lock the app.
  - A `screencapture` of the window comes out blank while protection is on.

### M2: Records and tables
- [x] The v1 migration, and creating, reading, updating and deleting records of every kind
- [x] A table for each kind with sorting, saved column layout and editing in place
- [x] Tags; archive, restore and delete forever
- [x] FTS search and the filter bar
- [x] Detail column with fields and notes
- [x] Debug-only "Generate sample data" using obviously fake names
- **Accept:**
  - Records of every kind can be created, edited and archived using only the keyboard.
  - A search finds a word inside a note.
  - 10,000 generated records scroll smoothly, and search returns in under 100 ms.

### Backups (moved up from M6, after M2)
- [x] Automatic encrypted backups on lock, and Back Up Now
- [x] Export, and restore from every screen, including when the database is damaged or missing
- [x] Selected text stays out of Services, Look Up and the text menu's extras
- **Accept:**
  - Locking makes an encrypted backup with no action from Drew.
  - Restoring a backup preserves everything.
  - A damaged database can't replace a good backup, and can be restored from the lock screen.

### M3: Links
- [x] Built-in link types seeded, with the Link Types settings
- [x] Link picker with inline record creation, and the Links section with navigation
- [x] Bulk "Link to…", and the ⌘K palette
- **Accept:**
  - Twelve selected people can be linked to an org as "member of" in one action.
  - The org then lists them under "members".
  - A symmetric link shows on both records.
  - Deleting a record forever removes its links.

### M4: Activity and follow-ups
- [x] Interactions with participants, and the Quick Log sheet
- [x] Last contact; follow-ups
- [x] Smart lists: Follow-ups, Going Cold, Recently Touched
- **Accept:**
  - A meeting logged with 3 people and 1 org shows up on all four records and updates their last contact.
  - A follow-up appears in the Follow-ups list and clears when marked Done.

### M5: Ladders, custom fields and stances
- [x] Editable engagement ladders, and the adversarial ladder for orgs
- [x] Custom fields: the definitions UI, table columns, editing in the detail column, filtering and sorting
- [x] Issues and stances with history; stance columns in tables; the Spectrum view with drag
- **Accept:**
  - A "Neighborhood" choice column can be added and sorted.
  - An org can be moved from Partner to Adversary in one step, and the "Adversary or stronger" filter then finds it.
  - A stance change shows up in the history.
  - Dragging in the Spectrum view creates a new stance dated today.

### M6: Merging, import/export and Obsidian
Plan: `docs/plans/2026-12-20-m6-merge-import-obsidian.md`.
- [x] Merging 2 to 10 records, with one undo step (§5)
- [x] Find Duplicates…, with Not the Same remembered
- [x] CSV import with column mapping, duplicate handling and linked-record columns
- [x] vCard import (moved up from M8)
- [x] CSV and JSON export
- [x] Vault picker and bookmark; wiki link picker; opening `obsidian://` links
- **Accept:**
  - Two people from different sources, each with part of the information, merge into one with nothing lost, and ⌘Z brings both back.
  - Find Duplicates… finds them by email, phone or name, and nothing is merged unless Drew merges it.
  - A messy sample CSV (with a BOM, quotes, line breaks inside fields and an Organization column) imports as people linked to orgs.
  - Clicking a linked note opens it in Obsidian. Renaming that note in the vault makes the link show as broken, with "Relink…".

### M7: Email, maps, contact cards and polish
Plan: `docs/plans/2026-12-21-m7-email-cards-and-polish.md`. This is the last milestone of v1.
- [x] The small gaps: a CSV with no heading row, drafts of stances and follow-ups, a new issue from Set Stance, and a check that a folder is an Obsidian vault
- [x] Every action available from a menu
- [x] Logging an email from a file, and opening an address in the email app or Apple Maps
- [x] vCard export of selected people, with the notes checkbox (this was M8)
- [x] Empty states, onboarding copy, app icon
- [ ] VoiceOver pass, performance pass, Settings complete
- **Accept:**
  - Dropping an email on the window fills in a log entry with its date, its subject and whoever is in Roster. The message is never read, and nobody is added unless Drew adds them.
  - An exported `.vcf` opens in Contacts.app with the right name, email, phone, address, org and title. It contains no notes unless the checkbox was ticked.
  - No Contacts permission prompt appears at any point, and no new entitlement was added.

## 10. Later (not in v1)

- **A power-map view** (influence against stance), built from links and stances.
- **Saved filtered views** in the sidebar.
- **Pasting rows from a spreadsheet** (tab-separated) straight into a table.
- **Sending a follow-up to Todoist** via its URL scheme. That text would then be stored in Todoist's cloud.
- **Key rotation** (`PRAGMA rekey` plus a new recovery key).

## 11. Decisions and open questions

**Decided 2026-12-19**

1. **Name.** Roster.
2. **Idle lock.** 5 minutes by default.
3. **Screen-share protection.** On by default. It also blanks Drew's own screenshots of the app.
4. **Going cold.** Volunteer and above, with 90 days of no contact.
5. **Org ladder.** The labels (Aware → Core partner) stay as they are.
6. **Adversarial ladder.** Orgs get one, mirroring the engagement ladder (Wary → Lead adversary). An org holds one spot across both ladders.

**Decided 2026-12-19, with the M2 plan**

7. **The table** is AppKit, not SwiftUI, because of speed.
8. **Column layouts** are saved in the encrypted database, not in Mac preferences.
9. **Undo** covers edits, tags, engagement and archiving, and is cleared on lock.
10. **Search** has a small helper table, `searchEntry`.

**Decided 2026-12-19, with the backups plan**

11. **Backups come before links,** and no real people go in until Drew has tested them.
12. **Today's backup is refreshed at every lock** if anything changed, instead of being made once a day.
13. **Restoring works without unlocking first,** with Touch ID or the recovery key.
14. **Delete Forever leaves older backups alone.** The confirmation says so.
15. **The text menu** keeps only Cut, Copy, Paste, and Paste and Match Style.

**Decided 2026-12-19, with the links plan**

16. **Back and Forward** return to where a link was followed from.
17. **Links can be edited and removed,** and ⌘Z undoes it.
18. **Built-in link types** can be renamed and hidden, but never deleted.
19. **The same current link can't be added twice.**

**Decided 2026-12-19, with the logging plan**

20. **A half-written log entry survives locking,** in the encrypted database.
21. **A "Note" doesn't count as contact.**
22. **Log entries can't be dated after today.**
23. **Log entries can be edited and deleted.** Deleting asks first, and ⌘Z undoes all three.
24. **Quick Log can add someone new,** once the entry is saved.

**Decided 2026-12-19, with the ladders, columns and stances plan**

25. **Removing a ladder level asks where its records go,** and adding or removing one clears the undo history.
26. **A column's type can't change once it's made,** except between Text and Long Text.
27. **Deleting a column can't be undone.** It asks first, and clears the undo history.
28. **Columns filter by value or by blank,** and ranges of numbers and dates can come later.
29. **The Spectrum opens in the middle of the window,** where five columns of names fit. The detail column is too narrow for it.
30. **A stance can be deleted from the history,** after a question. Changing one still always adds a new one.
31. **Stances can't be dated after today,** like log entries.

**Decided 2026-12-20** (with the M6 plan)

32. **Merging is new, and only Drew starts one.** Find Duplicates… lists look-alikes. Nothing is ever merged automatically, so the Merge choice during an import is gone: each row is created or skipped.
33. **After a merge, the leftover records go to the Archive** with their own fields, so a wrong merge can still be looked up weeks later.
34. **vCard import moves up from M8** to M6, right after CSV. vCard export stays in M8.
35. **Roster reads vCards itself,** instead of Apple's `CNContactVCardSerialization`.
36. **The Obsidian part comes last in M6,** because getting people in matters more.
37. **A small new table, `notDuplicate`,** remembers what Drew said isn't the same.
38. **⌘Z after an import deletes the records it made,** for good and not into the Archive.

**Decided 2026-12-21** (with the M7 plan)

39. **No iPhone app and no syncing,** so they're off the "Later" list.
40. **M8 is part of M7,** which is the last milestone of v1. Roster is installed after it.
41. **An email can be logged from a file.** Roster reads only the top of it, never the message or its attachments. It never connects to an account.
42. **An address can open in the email app or in Apple Maps,** one record at a time. It's the only thing in the link.
43. **A CSV's first row doesn't have to be headings.**
44. **Set Stance and Set Follow-up keep what's typed when Roster locks,** encrypted, like Log Interaction does.
45. **The Debug copy has its own icon.**

Nothing is open right now.
