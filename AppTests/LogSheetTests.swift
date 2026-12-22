import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Quick Log, the way Drew would use it with only the keyboard.
@MainActor
struct LogSheetTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
                .background(WindowUndo(records: records))
                .showsProblems(of: records, if: records.sheet == nil)
        }
    }

    private func add(_ kind: RecordKind, _ names: String...) throws -> [String] {
        try names.map { try vault.records.create(kind, name: $0).id }
    }

    private func select(_ ids: [String], in section: RecordsModel.Section = .kind(.person)) async throws {
        records.section = section
        #expect(try await eventually { records.rowsSection == section && Set(ids).isSubset(of: records.rows.map(\.id)) })
        records.selection = Set(ids)
    }

    /// Opens the sheet and waits for the cursor.
    private func sheet() async throws -> TestWindow {
        let window = TestWindow(Host(records: records))
        records.askToLog()
        #expect(try await eventually { window.focus?.hasPrefix("Like “Coffee") == true }, "\(window.focus ?? "nil") \(window.texts)")
        return window
    }

    /// The sheet's contents, without a window.
    private func open() throws -> Logging {
        records.askToLog()
        return try current()
    }

    private func current() throws -> Logging {
        guard case .log(let logging) = records.sheet else { throw CancellationError() }
        return logging
    }

    private func entries(of id: String) throws -> [Interaction] { try vault.interactions.interactions(of: id) }

    private func typed(_ day: String) -> String { LinkDetails.typed(day) }

    private func pause() async throws { try await Task.sleep(for: .milliseconds(50)) }

    /// Choosing someone empties the field for the next name.
    private func waitForEmptyField(in window: TestWindow) async throws {
        #expect(try await eventually { window.views(NSTextField.self).contains { $0.accessibilityLabel() == "With" && $0.stringValue.isEmpty } })
    }

    // MARK: With the keyboard

    @Test func aOneOnOneTakesOnlyTheKeyboard() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let window = try await sheet()
        #expect(window.shows("Log Interaction") && window.shows("Sample Person"))
        try window.type("Coffee")
        try await pause()
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        let entry = try #require(try entries(of: person).first)
        #expect(entry.details.summary == "Coffee" && entry.details.type == .oneOnOne)
        #expect(abs(Timestamp.date(from: entry.details.occurredAt)!.timeIntervalSinceNow) < 120)
        #expect(records.undoManager?.undoActionName == "Log")
        window.close()
    }

    /// Every field, in order, without the mouse.
    @Test func returnMovesThroughTheFields() async throws {
        _ = try add(.person, "Sample Person")
        _ = try add(.org, "Tenants United")
        let window = try await sheet()
        try window.type("Rent board hearing")
        try await pause()
        try window.press(.enter)
        // The type is a menu, and typing M finds Meeting.
        #expect(try await eventually { !(window.front.firstResponder is NSTextView) })
        try window.press(.down)
        try window.press(.enter)
        #expect(try await eventually { window.focus == TypedDate.text(.now, isDay: false) || window.focus?.contains("/") == true }, "\(window.focus ?? "nil")")
        try window.press(.enter)
        #expect(try await eventually { window.focus == "With" }, "\(window.focus ?? "nil")")
        try window.type("sample")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { try current().chips.map(\.name) == ["Sample Person"] })
        try await waitForEmptyField(in: window)
        try window.type("ten")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { try current().chips.count == 2 })
        try await waitForEmptyField(in: window)
        #expect(window.focus == "With")
        // Nothing typed, so Return moves on.
        try window.press(.enter)
        #expect(try await eventually { window.focus == nil && window.front.firstResponder is NSTextView })
        try window.type("They want to speak next time.")
        try window.press(.enter)
        try window.type("Follow up.")
        try await pause()
        // Tab leaves the notes and doesn't end up in them.
        try window.press(.tab)
        #expect(try await eventually { !(window.front.firstResponder is NSTextView) })
        try window.press(.space)
        #expect(try await eventually { try current().hasFollowUp })
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        let org = try #require(try vault.records.rows(RecordQuery(kind: .org)).first?.id)
        let entry = try #require(try entries(of: org).first)
        #expect(entry.details.summary == "Rent board hearing" && entry.details.type == .call)
        #expect(entry.details.body == "They want to speak next time.\nFollow up.")
        #expect(entry.participants.map(\.name).sorted() == ["Sample Person", "Tenants United"])
        window.close()
    }

    @Test func theTypeFollowsTheArrowsAndLetters() async throws {
        struct Host: View {
            @Bindable var logging: Logging
            var body: some View {
                VStack {
                    TextField("Before", text: $logging.summary)
                    KeyboardPicker(title: "Type", selection: $logging.type, choices: InteractionType.allCases.map { ($0, $0.title) })
                }
                .frame(width: 300, height: 100)
            }
        }
        let logging = Logging([], search: RecordSearch(.empty, canCreate: true))
        let window = TestWindow(Host(logging: logging))
        let field = try #require(window.views(NSTextField.self).first)
        window.window.makeFirstResponder(field)
        try window.press(.tab)
        #expect(try await eventually { !(window.window.firstResponder is NSTextView) })
        try window.press(.down)
        #expect(try await eventually { logging.type == .call })
        try window.press(.up)
        try window.press(.up)
        #expect(try await eventually { logging.type == .oneOnOne })
        for expected in [InteractionType.call, .canvass, .call] {
            try window.press(letter: "c")
            #expect(try await eventually { logging.type == expected })
            try await pause()
        }
        try window.press(letter: "z")
        try await pause()
        #expect(logging.type == .call)
        window.close()
    }

    // MARK: Who was there

    @Test func theSelectedRecordsAreFilledIn() async throws {
        #expect(try open().chips.isEmpty)
        records.sheet = nil
        let people = try (1...300).map { try add(.person, "Sample Person \($0)")[0] }
        try await select([people[4]])
        #expect(try open().chips.map(\.name) == ["Sample Person 5"])
        records.sheet = nil
        try await select(people)
        let window = try await sheet()
        #expect(try current().chips.count == 300)
        // They don't fill the sheet.
        #expect(window.shows("and 280 more"))
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try entries(of: people[299]).first?.participants.count == 300)
        window.close()
    }

    @Test func peopleCanBeAddedRemovedAndMade() async throws {
        let people = try add(.person, "Sample One", "Sample Two")
        try await select([people[0]])
        let window = try await sheet()
        for _ in 0..<3 { try window.press(.tab) }
        #expect(try await eventually { window.focus == "With" })
        // Whoever is in it already isn't offered again.
        try window.type("sample")
        #expect(try await eventually { try current().search.matches.map(\.name) == ["Sample Two"] })
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { try current().chips.map(\.name) == ["Sample One", "Sample Two"] })
        #expect(try await eventually { window.shows("Remove Sample Two") })
        try window.press(.delete)
        #expect(try await eventually { try current().chips.map(\.name) == ["Sample One"] })
        try window.click("Remove Sample One")
        #expect(try await eventually { try current().chips.isEmpty })
        // Now both can be found again.
        try window.type("sample")
        #expect(try await eventually { try current().search.matches.count == 2 })
        try current().search.text = ""
        try await waitForEmptyField(in: window)

        try window.type("Brand New")
        #expect(try await eventually { window.shows("Create “Brand New” as a new") })
        // Nothing is made until Drew chooses it.
        try await pause()
        try window.press(.enter)
        #expect(try current().chips.isEmpty)
        try window.press(.down)
        try window.press(.enter)
        #expect(try await eventually { window.shows("new") && window.shows("Remove Brand New") })
        #expect(try vault.records.rows(RecordQuery()).count == 2)
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        let made = try #require(try vault.records.rows(RecordQuery(kind: .person)).first { $0.name == "Brand New" })
        #expect(try entries(of: made.id).count == 1)
        window.close()
    }

    @Test func twoPeopleWithTheSameNameCanBeToldApart() async throws {
        let people = try add(.person, "Jordan Sample", "Jordan Sample", "Someone Else")
        for (number, id) in people.enumerated() { try vault.records.setText("jordan\(number)@example.org", of: .email, for: [id]) }
        try await select(people)
        let window = try await sheet()
        #expect(try await eventually { window.shows("jordan0@example.org") && window.shows("jordan1@example.org") })
        #expect(!window.shows("jordan2@example.org"))
        // The follow-up's list has the same names in it.
        try current().hasFollowUp = true
        #expect(try await eventually { window.texts.filter { $0.contains("jordan0@example.org") }.count == 2 })
        window.close()
    }

    /// A laptop's screen has room for about 850 points under the window's title bar.
    @Test func withManyPeopleItStillFitsOnTheScreen() async throws {
        try await select(try (1...300).map { try add(.person, "Sample Person With Quite a Long Name \($0)")[0] })
        let window = try await sheet()
        try current().hasFollowUp = true
        try current().search.text = "nobody"
        #expect(try await eventually { window.shows("Tomorrow") && window.shows("Create “nobody” as a new") })
        try await Task.sleep(for: .milliseconds(300))
        #expect(window.front.frame.height < 840)
        window.close()
    }

    /// Otherwise they'd be left out without a word.
    @Test func aNameThatWasTypedButNotChosenStopsIt() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let logging = try open()
        logging.search.text = "Jor"
        #expect(!records.save(logging))
        #expect(logging.complaint == "Choose who “Jor” is, or clear it.")
        logging.search.text = "Jord"
        #expect(logging.complaint == nil)
        logging.search.text = " "
        #expect(records.save(logging))
    }

    // MARK: What it refuses

    @Test func itSaysWhatIsWrong() async throws {
        let person = try add(.person, "Sample Person")[0]
        let empty = try open()
        #expect(!records.save(empty) && empty.complaint == "Add who was there.")
        // Fixing it takes the message away.
        empty.add(.init(id: .record(person), kind: .person, name: "Sample Person"))
        #expect(empty.complaint == nil)
        // A field can write back what it already has, and that isn't fixing anything.
        empty.remove(.record(person))
        #expect(!records.save(empty) && empty.complaint == "Add who was there.")
        empty.summary = empty.summary
        #expect(empty.complaint == "Add who was there.")
        empty.add(.init(id: .record(person), kind: .person, name: "Sample Person"))

        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now)!
        empty.when = TypedDate.text(tomorrow, isDay: false)
        #expect(!records.save(empty) && empty.complaint == "That hasn’t happened yet. Log it afterward, or set a follow-up.")
        for nonsense in ["", "yesterday", "13/45/2026 1:00 PM"] {
            empty.when = nonsense
            #expect(!records.save(empty) && empty.complaint?.hasPrefix("Type when it was, like ") == true)
        }
        empty.when = TypedDate.text(.now, isDay: false)
        empty.hasFollowUp = true
        empty.followUpDay = "soon"
        #expect(!records.save(empty) && empty.complaint?.hasPrefix("Type a day for the follow-up, like ") == true)
        empty.followUpDay = FollowUpDay.tomorrow.text()
        // With only one there'd be nothing to choose.
        empty.add(.init(id: .new(.person, name: "Second Person"), kind: .person, name: "Second Person"))
        for chip in empty.chips { empty.setFollowUp(false, for: chip) }
        #expect(!records.save(empty) && empty.complaint == "Choose who the follow-up is for.")
        #expect(try entries(of: person).isEmpty)
        #expect(records.problem == nil)
        empty.setFollowUp(true, for: empty.chips[0])
        #expect(records.save(empty) && empty.complaint == nil)
        #expect(try entries(of: person).count == 1)
    }

    @Test func theMessageShowsAndTheSheetStaysOpen() async throws {
        let window = try await sheet()
        try window.type("Coffee")
        try await pause()
        try window.press(.commandReturn)
        #expect(try await eventually { window.shows("Add who was there.") })
        #expect(window.window.attachedSheet != nil)
        window.close()
    }

    // MARK: Follow-ups and attendees

    @Test func aFollowUpIsForWhoeverIsTicked() async throws {
        let people = try add(.person, "One", "Two"), org = try add(.org, "Tenants United")[0]
        _ = try vault.records.setFollowUp(FollowUp(on: "2030-03-04", note: "Old"), for: [people[1]])
        try await select(people)
        let window = try await sheet()
        let logging = try current()
        records.add(.record(try #require(try vault.records.matches([org])[org]?.match)), to: logging)
        logging.hasFollowUp = true
        // People start ticked, and an org they came with doesn't.
        #expect(try await eventually { window.shows("replaces \(typed("2030-03-04"))") })
        #expect(logging.chips.map(logging.getsFollowUp) == [true, true, false])
        logging.setFollowUp(false, for: logging.chips[1])
        #expect(try await eventually { window.shows("stays \(typed("2030-03-04"))") })
        try window.click("In Two Weeks")
        #expect(try await eventually { logging.followUpDay == FollowUpDay.inTwoWeeks.text() })
        logging.followUpNote = "Ask about the hearing"
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        let twoWeeks = Timestamp.day(from: Calendar.current.date(byAdding: .day, value: 14, to: .now)!)
        let found = try vault.records.matches(people + [org])
        #expect(found[people[0]]?.followUp == FollowUp(on: twoWeeks, note: "Ask about the hearing"))
        #expect(found[people[1]]?.followUp == FollowUp(on: "2030-03-04", note: "Old"))
        #expect(found[org]?.followUp == nil)
        window.close()
    }

    /// With nobody there, it's the orgs that need the follow-up.
    @Test func withoutPeopleEveryoneStartsTicked() throws {
        let logging = Logging([], search: RecordSearch(.empty, canCreate: true))
        logging.add(.init(id: .record("1"), kind: .org, name: "Org"))
        #expect(logging.getsFollowUp(logging.chips[0]))
        logging.add(.init(id: .record("2"), kind: .person, name: "Person"))
        #expect(logging.chips.map(logging.getsFollowUp) == [false, true])
        // What Drew ticked stays the way it is.
        logging.setFollowUp(true, for: logging.chips[0])
        logging.remove(.record("2"))
        logging.add(.init(id: .record("3"), kind: .person, name: "Other"))
        #expect(logging.chips.map(logging.getsFollowUp) == [true, true])
    }

    @Test(arguments: [true, false]) func peopleAtAnEventBecomeItsAttendees(isTicked: Bool) async throws {
        let people = try add(.person, "One", "Two"), event = try add(.event, "Sample Rally")[0]
        try await select(people)
        let window = try await sheet()
        let logging = try current()
        #expect(!window.shows("Add people as attendees"))
        records.add(.record(try #require(try vault.records.matches([event])[event]?.match)), to: logging)
        #expect(try await eventually { window.shows("Add people as attendees") })
        if !isTicked {
            try window.click("Add people as attendees")
            #expect(try await eventually { !logging.addsAttendees })
        }
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try vault.links.links(of: event).count == (isTicked ? 2 : 0))
        window.close()
    }

    // MARK: Closing it

    @Test func cancelAsksOnlyIfSomethingWasWritten() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let window = try await sheet()
        // Choosing a type is easy to do again.
        try current().type = .call
        try await pause()
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })

        records.askToLog()
        #expect(try await eventually { window.focus?.hasPrefix("Like") == true })
        try window.type("Coffee")
        try await pause()
        try window.press(.escape)
        #expect(try await eventually { window.shows("Throw away what you wrote?") })
        // Esc again keeps writing.
        try window.press(.escape)
        #expect(try await eventually { !window.shows("Throw away what you wrote?") })
        #expect(try current().summary == "Coffee")
        try window.press(.escape)
        #expect(try await eventually { window.shows("Throw away what you wrote?") })
        try window.press(.commandD)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try entries(of: person).isEmpty)
        #expect(try vault.drafts.load() == nil)
        window.close()
    }

    // MARK: Undo

    @Test func loggingCanBeUndone() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        let logging = try open()
        logging.summary = "Coffee with Sample Person"
        #expect(records.save(logging))
        #expect(undo.undoActionName == "Log")
        undo.undo()
        #expect(try entries(of: person).isEmpty)
        #expect(records.selection == [person])
        undo.redo()
        #expect(try entries(of: person).count == 1)
    }

    // MARK: Editing an entry

    @Test func anEntryIsEditedInTheSameSheet() async throws {
        let people = try add(.person, "One", "Two")
        let at = "2026-11-02T17:30:45.000Z"
        let details = InteractionDetails(type: .call, occurredAt: at, summary: "Call", body: "Notes")
        _ = try vault.interactions.save(LogDraft(details: details, participants: people.map { .record($0) }))
        let entry = try #require(try entries(of: people[0]).first)
        try await select([people[0]])
        records.askToEdit(entry)
        let logging = try current()
        #expect(logging.title == "Edit Entry" && logging.type == .call && logging.body == "Notes" && logging.chips.count == 2)
        #expect(!logging.hasWriting)
        logging.summary = "Longer call"
        logging.removeLast()
        #expect(logging.hasWriting)
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        #expect(records.save(logging))
        #expect(undo.undoActionName == "Entry Change")
        let saved = try #require(try entries(of: people[0]).first)
        // The seconds that the sheet doesn't show are still there.
        #expect(saved.details == InteractionDetails(type: .call, occurredAt: at, summary: "Longer call", body: "Notes"))
        #expect(saved.participants.count == 1)
        #expect(try entries(of: people[1]).isEmpty)
        undo.undo()
        #expect(try entries(of: people[1]).first?.details.summary == "Call")
    }

    // MARK: Locking

    @Test func lockingKeepsAHalfWrittenEntry() async throws {
        let app = try TestApp()
        try app.add("Sample Person")
        let first = app.model.records!
        #expect(try await eventually { first.rows.count == 1 })
        first.selection = [first.rows[0].id]
        first.askToLog()
        guard case .log(let logging) = first.sheet else { return #expect(Bool(false)) }
        logging.summary = "Coffee about the rent campaign"
        logging.body = "Half a tho"
        logging.when = "12/1"
        logging.type = .event
        logging.add(.init(id: .new(.org, name: "Brand New"), kind: .org, name: "Brand New"))
        logging.hasFollowUp = true
        logging.followUpNote = "Bring flyers"
        logging.setFollowUp(false, for: logging.chips[0])
        logging.setFollowUp(true, for: logging.chips[1])
        app.model.lock(.menu)
        // Nothing of it is left in memory.
        #expect(logging.summary.isEmpty && logging.body.isEmpty && logging.followUpNote.isEmpty && logging.chips.isEmpty)
        #expect(logging.draft.participants.isEmpty && logging.search.choices.isEmpty)

        try await app.model.unlock()
        guard case .log(let back) = app.model.records?.sheet else { return #expect(Bool(false)) }
        #expect(back.wasInterrupted)
        #expect(back.summary == "Coffee about the rent campaign" && back.body == "Half a tho" && back.when == "12/1" && back.type == .event)
        #expect(back.chips.map(\.name) == ["Sample Person", "Brand New"])
        #expect(back.hasFollowUp && back.followUpNote == "Bring flyers" && back.chips.map(back.getsFollowUp) == [false, true])
        // Locking again before it's finished keeps it again.
        app.model.lock(.menu)
        try await app.model.unlock()
        guard case .log(let again) = app.model.records?.sheet else { return #expect(Bool(false)) }
        #expect(again.summary == "Coffee about the rent campaign")
    }

    private func resumed(_ change: (Logging) -> Void = { $0.summary = "Coffee" }) async throws -> (RecordsModel, AppDatabase) {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        change(try open())
        records.close()
        let database = try vault.reopenedDatabase()
        return (RecordsModel(database: database), database)
    }

    @Test(arguments: [true, false]) func savingOrCancelingForgetsTheDraft(isSaved: Bool) async throws {
        let (later, database) = try await resumed()
        let window = TestWindow(Host(records: later))
        #expect(try await eventually { window.shows("Roster locked before this was saved.") })
        #expect(try DraftRepository(database).load() != nil)
        #expect(try await eventually { window.focus?.hasPrefix("Like") == true })
        if isSaved {
            try window.press(.commandReturn)
        } else {
            try window.press(.escape)
            #expect(try await eventually { window.shows("Throw away what you wrote?") })
            try window.press(.commandD)
        }
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try DraftRepository(database).load() == nil)
        #expect(RecordsModel(database: database).sheet == nil)
        window.close()
    }

    /// Done has already taken the follow-up off, so its note is only in the sheet.
    @Test func lockingAfterDoneKeepsTheFollowUpsNote() async throws {
        let person = try add(.person, "Sample Person")[0]
        _ = try vault.records.setFollowUp(FollowUp(on: "2026-12-01", note: "Ask about flyers"), for: [person])
        try await select([person])
        records.finishFollowUps()
        records.close()
        let later = RecordsModel(database: try vault.reopenedDatabase())
        guard case .log(let logging) = later.sheet else { return #expect(Bool(false)) }
        #expect(logging.summary == "Ask about flyers" && logging.isAboutFollowUp && logging.chips.map(\.name) == ["Sample Person"])
    }

    /// Cancel doesn't ask about these, because they're quick to choose again. But Drew didn't choose to lock.
    @Test(arguments: ["when", "type", "name"]) func lockingKeepsEvenTheSmallThings(what: String) async throws {
        let (later, _) = try await resumed {
            switch what {
            case "when": $0.when = "12/1/2026, 9:00 AM"
            case "type": $0.type = .canvass
            default: $0.search.text = "Half a na"
            }
        }
        guard case .log(let logging) = later.sheet else { return #expect(Bool(false)) }
        switch what {
        case "when": #expect(logging.when == "12/1/2026, 9:00 AM")
        case "type": #expect(logging.type == .canvass)
        default: #expect(logging.search.text == "Half a na")
        }
    }

    @Test func attendeesStartTickedAfterLockingToo() async throws {
        let event = try add(.event, "Sample Event")[0]
        let (later, _) = try await resumed()
        guard case .log(let logging) = later.sheet else { return #expect(Bool(false)) }
        #expect(!logging.canAddAttendees)
        logging.add(.init(id: .record(event), kind: .event, name: "Sample Event"))
        #expect(logging.canAddAttendees && logging.addsAttendees)
        #expect(try logging.entry().addsAttendees)
        logging.remove(.record(event))
        #expect(try !logging.entry().addsAttendees)
    }

    /// The backup that locking makes has the draft in it.
    @Test func aRestoredBackupBringsBackItsDraft() async throws {
        let app = try TestApp()
        try app.add("Sample Person")
        app.model.records?.askToLog()
        guard case .log(let logging) = app.model.records?.sheet else { return #expect(Bool(false)) }
        logging.summary = "Coffee"
        app.model.lock(.menu)
        let backup = try #require(app.model.vault.backups.list().first)
        app.model.panels.chooseFile = { _ in backup.url }
        try await app.model.unlock()
        app.model.records?.sheet = nil
        await app.model.restore.start()
        app.model.restore.confirm()
        guard case .log(let back) = app.model.records?.sheet else { return #expect(Bool(false)) }
        #expect(back.summary == "Coffee" && back.wasInterrupted)
    }

    /// There's nothing to bring back if nothing was typed.
    @Test func anUntouchedSheetIsNotKept() async throws {
        let (later, database) = try await resumed { _ in }
        #expect(later.sheet == nil)
        #expect(try DraftRepository(database).load() == nil)
    }

    @Test func lockingKeepsAnEditToo() async throws {
        let person = try add(.person, "Sample Person")[0]
        let details = InteractionDetails(type: .call, occurredAt: "2026-11-02T17:30:45.000Z", summary: "Call", body: "Notes")
        _ = try vault.interactions.save(LogDraft(details: details, participants: [.record(person)]))
        records.askToEdit(try #require(try entries(of: person).first))
        try current().summary = "Longer call"
        records.close()
        let database = try vault.reopenedDatabase()
        let later = RecordsModel(database: database)
        guard case .log(let logging) = later.sheet else { return #expect(Bool(false)) }
        #expect(logging.title == "Edit Entry")
        #expect(later.save(logging))
        let saved = try InteractionRepository(database).interactions(of: person)
        // It's changed and not logged twice.
        #expect(saved.map(\.details.summary) == ["Longer call"])
    }

    /// macOS keeps a closed sheet's window, and whatever its views hold, for as long as it likes.
    @Test func closingTheSheetForgetsTheNames() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let window = try await sheet()
        let logging = try current()
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { logging.chips.isEmpty })
        logging.search.text = "sample"
        #expect(logging.search.matches.isEmpty)
        window.close()
    }

    // MARK: When something goes wrong

    /// The message has to be in front of the sheet, while what Drew wrote is still in it.
    @Test func aSaveThatFailsSaysSoAndKeepsWhatWasWritten() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let window = try await sheet()
        try window.type("A page of notes")
        try await pause()
        try vault.database.close()
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet?.attachedSheet != nil })
        let alert = try #require(window.window.attachedSheet?.attachedSheet)
        #expect(records.problem != nil)
        let ok = try #require(alert.defaultButtonCell)
        ok.performClick(nil)
        #expect(try await eventually { window.window.attachedSheet?.attachedSheet == nil && records.problem == nil })
        #expect(try current().summary == "A page of notes")
        window.close()
    }

    /// A confirmation closes before its work is done, and the message can't go down with it.
    @Test func aConfirmationThatFailsSaysSoToo() async throws {
        let person = try add(.person, "Sample Person")[0]
        let details = InteractionDetails(type: .call, occurredAt: "2026-11-02T17:30:45.000Z", summary: "Call")
        _ = try vault.interactions.save(LogDraft(details: details, participants: [.record(person)]))
        try await select([person])
        let window = TestWindow(Host(records: records))
        records.askToDelete(try #require(try entries(of: person).first))
        #expect(try await eventually { window.shows("Delete “Call”?") })
        try vault.database.close()
        try window.click("Delete Entry")
        #expect(try await eventually { records.sheet == nil && window.window.attachedSheet?.defaultButtonCell?.title == "OK" })
        try await Task.sleep(for: .milliseconds(500))
        #expect(records.problem != nil)
        #expect(window.window.attachedSheet?.defaultButtonCell?.title == "OK")
        window.close()
    }

    /// While it closes, the question is still there for a moment. If it showed the message, they'd go away together.
    @Test func aSheetThatsClosingLeavesTheMessageToTheWindow() async throws {
        let person = try add(.person, "Sample Person")[0]
        _ = try vault.interactions.save(LogDraft(details: InteractionDetails(type: .call, occurredAt: "2026-11-02T17:30:45.000Z", summary: "Call"), participants: [.record(person)]))
        let question = RecordsModel.Sheet.deleteEntry(try #require(try entries(of: person).first))
        let window = TestWindow(SheetView(sheet: question, records: records))
        #expect(try await eventually { window.shows("Delete “Call”?") })
        records.problem = "Sample problem"
        try await Task.sleep(for: .milliseconds(400))
        #expect(window.window.attachedSheet == nil && records.problem == "Sample problem")
        // One that's open does show it.
        records.sheet = question
        #expect(try await eventually { window.window.attachedSheet != nil })
        window.close()
    }

    /// Two quick ⌘Returns can both arrive before the sheet closes.
    @Test func savingTwiceLogsItOnce() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person])
        let logging = try open()
        logging.summary = "Coffee"
        #expect(records.save(logging) && records.save(logging))
        #expect(try entries(of: person).count == 1)
    }

    /// The With field gets Esc before the sheet's buttons do.
    @Test func escLeavesTheQuestionFromTheWithField() async throws {
        let window = try await sheet()
        try window.type("Coffee")
        try await pause()
        for _ in 0..<3 {
            try window.press(.enter)
            try await pause()
        }
        #expect(window.focus == "With")
        try window.press(.escape, isForText: true)
        #expect(try await eventually { window.shows("Throw away what you wrote?") })
        try window.press(.escape, isForText: true)
        #expect(try await eventually { !window.shows("Throw away what you wrote?") })
        #expect(window.window.attachedSheet != nil)
        // Writing on is an answer too.
        try window.press(.escape, isForText: true)
        #expect(try await eventually { window.shows("Throw away what you wrote?") })
        try window.type("Sam")
        #expect(try await eventually { !window.shows("Throw away what you wrote?") })
        window.close()
    }

    /// With one person left there's nothing to tick, so the follow-up is for them.
    @Test func theLastOneLeftGetsTheFollowUp() async throws {
        let people = try add(.person, "One", "Two")
        try await select(people)
        let logging = try open()
        logging.hasFollowUp = true
        let one = logging.chips[0]
        logging.setFollowUp(false, for: one)
        logging.remove(logging.chips[1].id)
        #expect(try logging.entry().followUpFor == [one.id])
        // Adding someone back starts over.
        logging.setFollowUp(false, for: one)
        logging.remove(one.id)
        logging.add(one)
        #expect(logging.getsFollowUp(one))
    }

    // MARK: Where it's opened from

    @Test func theTableMenuSaysHowMany() async throws {
        let people = try add(.person, "One", "Two")
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.views(RecordTableView.self).first?.numberOfRows == 2 })
        let table = try #require(window.views(RecordTableView.self).first)
        let controller = try #require(table.delegate as? RecordTableController)
        let menu = NSMenu()
        controller.fill(menu, clicking: 0)
        #expect(menu.items.map(\.title).contains("Log Interaction…"))
        records.selection = Set(people)
        #expect(try await eventually { table.selectedRowIndexes.count == 2 })
        controller.fill(menu, clicking: 0)
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == "Log Interaction with Selected…" }))
        #expect(try current().chips.count == 2)
        window.close()
    }
}
