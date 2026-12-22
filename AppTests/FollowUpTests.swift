import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Setting follow-ups, getting them done, and the list of them.
@MainActor
struct FollowUpTests {
    private final class Clock { var now = Date.now }

    private let vault: TestVault
    private let records: RecordsModel
    private let clock = Clock()
    private let center = NotificationCenter()
    private let ownUndo = UndoManager()
    /// A window with a table in it brings its own.
    private var undo: UndoManager { records.undoManager ?? ownUndo }

    init() throws {
        vault = try TestVault()
        let clock = clock
        records = RecordsModel(database: vault.database, center: center) { clock.now }
        ownUndo.groupsByEvent = false
        records.undoManager = ownUndo
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    SidebarView(records: records).frame(width: 200, height: 420)
                    RecordListView(records: records).frame(width: 900, height: 300)
                }
                DetailView(records: records).frame(width: 340, height: 720)
            }
            .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func add(_ kind: RecordKind, _ names: String...) throws -> [String] {
        try names.map { try vault.records.create(kind, name: $0).id }
    }

    /// A day from today, like `2026-12-19`.
    private func day(_ offset: Int) -> String { Timestamp.day(offset, after: Timestamp.day(from: clock.now))! }

    private func set(_ day: String, _ note: String? = nil, for ids: [String]) throws {
        _ = try vault.records.setFollowUp(FollowUp(on: day, note: note), for: ids)
    }

    private func followUp(of id: String) throws -> [String?] {
        let row = try #require(try vault.records.record(id: id)).row
        return [row.followUpOn, row.followUpNote]
    }

    private func select(_ ids: [String], in section: RecordsModel.Section = .kind(.person)) async throws {
        records.section = section
        #expect(try await eventually { records.rowsSection == section && Set(ids).isSubset(of: records.rows.map(\.id)) })
        records.selection = Set(ids)
    }

    private func logging() throws -> Logging {
        guard case .log(let logging) = records.sheet else { throw CancellationError() }
        return logging
    }

    private func pause() async throws { try await Task.sleep(for: .milliseconds(50)) }

    private func controller(in window: TestWindow) throws -> RecordTableController {
        func find(_ view: NSView?) -> RecordTableView? { view as? RecordTableView ?? view?.subviews.lazy.compactMap(find).first }
        return try #require(find(window.window.contentView)?.delegate as? RecordTableController)
    }

    // MARK: Setting one

    @Test func aFollowUpIsSetWithTheKeyboard() async throws {
        let person = try add(.person, "Sample Person")
        #expect(!records.canSetFollowUp)
        try await select(person)
        #expect(records.canSetFollowUp && !records.canFinishFollowUp)
        let window = TestWindow(Host(records: records))
        records.askForFollowUp()
        #expect(try await eventually { window.shows("Set Follow-up") && window.focus == "Follow-up Day" && window.prompt == FollowUpDay.inAWeek.text() }, "\(window.focus ?? "nil")")
        try window.type(LinkDetails.typed(day(3)))
        try await pause()
        try window.press(.tab)
        #expect(try await eventually { window.focus == "Follow-up Note" })
        try window.type("Ask about flyers")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try followUp(of: person[0]) == [day(3), "Ask about flyers"])
        #expect(records.canFinishFollowUp)
        #expect(undo.undoActionName == "Follow-up")
        undo.undo()
        #expect(try followUp(of: person[0]) == [nil, nil])
        window.close()
    }

    @Test func aButtonFillsInTheDay() async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        let window = TestWindow(Host(records: records))
        records.askForFollowUp()
        #expect(try await eventually { window.window.attachedSheet != nil })
        try window.click("In Two Weeks")
        try await pause()
        try window.click("Set")
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try followUp(of: person[0]) == [day(14), nil])
        window.close()
    }

    @Test func aBadDayKeepsTheSheetOpen() async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        let window = TestWindow(Host(records: records))
        records.askForFollowUp()
        #expect(try await eventually { window.focus == "Follow-up Day" && window.prompt == FollowUpDay.inAWeek.text() })
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type a day for the follow-up") })
        try window.type("soon")
        #expect(try await eventually { !window.shows("Type a day for the follow-up") })
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type a day for the follow-up") })
        #expect(window.window.attachedSheet != nil)
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try followUp(of: person[0]) == [nil, nil])
        window.close()
    }

    @Test func theSheetStartsWithTheFollowUpTheyHave() async throws {
        let people = try add(.person, "One", "Two", "Three")
        try set(day(2), "Flyers", for: [people[0]])
        try await select([people[0]])
        let one = try #require(entry())
        #expect(one.day == LinkDetails.typed(day(2)) && one.note == "Flyers" && one.replaces == 0)
        one.note = "Posters"
        #expect(records.save(one))
        #expect(try followUp(of: people[0]) == [day(2), "Posters"])
        // Emptying the day takes it off.
        let again = try #require(entry())
        again.day = ""
        #expect(records.save(again))
        #expect(try followUp(of: people[0]) == [nil, nil])
        #expect(records.sheet == nil || !records.canFinishFollowUp)
    }

    private func entry() -> FollowUpEntry? {
        records.askForFollowUp()
        if case .setFollowUp(let entry) = records.sheet { return entry }
        return nil
    }

    @Test func manyAreSetAtOnceAndUndoneAtOnce() async throws {
        let people = try add(.person, "One", "Two", "Three")
        try set(day(2), "Flyers", for: [people[0]])
        try await select(people)
        let window = TestWindow(Host(records: records))
        records.askForFollowUp()
        #expect(try await eventually { window.shows("Set Follow-up for 3 Records") })
        // They don't share one, so it starts blank and says what would go.
        #expect(window.shows("1 of them has a follow-up already. This replaces it."))
        try await pause()
        try window.type(LinkDetails.typed(day(5)))
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        for id in people { #expect(try followUp(of: id) == [day(5), nil]) }
        undo.undo()
        #expect(try followUp(of: people[0]) == [day(2), "Flyers"])
        #expect(try followUp(of: people[1]) == [nil, nil])
        window.close()
    }

    // MARK: In the table

    @Test func theDayAndNoteAreEditedInTheTable() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(2), "Flyers", for: person)
        try await select(person)
        records.edit(.followUpOn, to: day(4), for: person)
        #expect(try followUp(of: person[0]) == [day(4), "Flyers"], "moving it keeps the note")
        #expect(undo.undoActionName == "Follow-up")
        records.type("Posters", in: .followUpNote, of: person[0])
        records.saveDrafts()
        #expect(try followUp(of: person[0]) == [day(4), "Posters"])
        #expect(undo.undoActionName == "Follow-up")
        records.edit(.followUpOn, to: nil, for: person)
        #expect(try followUp(of: person[0]) == [nil, nil])
        undo.undo()
        #expect(try followUp(of: person[0]) == [day(4), "Posters"])
        undo.undo()
        undo.undo()
        #expect(try followUp(of: person[0]) == [day(2), "Flyers"])
    }

    /// A note is about a follow-up, so without one there's nothing to write it on.
    @Test func aNoteWithoutADayOpensTheSheet() async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        records.setColumn(.followUpNote, isVisible: true)
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { (try? controller(in: window).content.rows.count) == 1 })
        let controller = try controller(in: window)
        func open() { controller.open(row: 0, column: controller.table.column(withIdentifier: .init("followUpNote"))) }
        open()
        #expect(controller.editing == nil)
        #expect(entryIsOpen)
        records.sheet = nil
        #expect(try await eventually { window.window.attachedSheet == nil })
        try set(day(1), for: person)
        #expect(try await eventually { controller.content.rows.first?.followUpOn != nil })
        open()
        #expect(controller.editing?.column == .field(.followUpNote))
        window.close()
    }

    private var entryIsOpen: Bool { if case .setFollowUp = records.sheet { true } else { false } }

    // MARK: Done

    @Test func doneOpensQuickLogWithTheNote() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(-1), "Ask about flyers", for: person)
        try await select(person, in: .followUps)
        records.finishFollowUps()
        #expect(try followUp(of: person[0]) == [nil, nil])
        let logging = try logging()
        #expect(logging.isAboutFollowUp && logging.summary == "Ask about flyers" && logging.chips.map(\.name) == ["Sample Person"])
        #expect(undo.undoActionName == "Follow-up Done")
        #expect(try await eventually { records.rows.isEmpty })
        // It's still open, so what gets logged shows up next to it.
        #expect(records.detail?.id == person[0])
        records.sheet = nil
        undo.undo()
        #expect(try followUp(of: person[0]) == [day(-1), "Ask about flyers"])
        #expect(try await eventually { records.rows.count == 1 })
        #expect(records.selection == [person[0]])
        #expect(undo.redoActionName == "Follow-up Done")
    }

    @Test func doneSavesANoteThatWasJustTyped() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(1), "Flyers", for: person)
        try await select(person)
        records.type("Posters", in: .followUpNote, of: person[0])
        records.finishFollowUps()
        #expect(try logging().summary == "Posters")
    }

    @Test func doneWithSeveralOnlyClearsThem() async throws {
        let people = try add(.person, "One", "Two", "Three")
        try set(day(0), for: Array(people[0...1]))
        try set(day(1), for: [people[2]])
        try await select(Array(people[0...1]), in: .followUps)
        records.finishFollowUps()
        #expect(records.sheet == nil)
        for id in people[0...1] { #expect(try followUp(of: id) == [nil, nil]) }
        // The next one in the list is ready to go.
        #expect(records.selection == [people[2]])
        undo.undo()
        for id in people[0...1] { #expect(try followUp(of: id) == [day(0), nil]) }
        #expect(try await eventually { records.selection == Set(people[0...1]) })
    }

    @Test func thereIsNothingToFinishWithoutAFollowUp() async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        records.finishFollowUps()
        #expect(records.sheet == nil && !undo.canUndo)
    }

    // MARK: In the detail column

    @Test func theDetailColumnHasTheFollowUp() async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.shows("Set Follow-up…") })
        try set(day(3), "Flyers", for: person)
        #expect(try await eventually { window.shows("Flyers") && window.shows("Done") })
        #expect(!window.shows("Set Follow-up…"))
        try window.click("Done")
        #expect(try await eventually { window.shows("The follow-up is done.") })
        #expect(try logging().summary == "Flyers")
        #expect(try followUp(of: person[0]) == [nil, nil])
        window.close()
    }

    /// Each part that's typed or changed saves the date, and the cursor has to stay for the next one.
    @Test func theDateKeepsTheCursorWhileItChanges() async throws {
        let person = try add(.person, "Sample Person")
        try set("2027-01-15", for: person)
        try await select(person)
        let window = TestWindow(DetailView(records: records).frame(width: 340, height: 720))
        #expect(try await eventually { window.views(NSDatePicker.self).count == 1 })
        let picker = try #require(window.views(NSDatePicker.self).first)
        #expect(window.window.makeFirstResponder(picker))
        try await pause()
        for expected in ["2027-02-15", "2027-03-15"] {
            try window.press(.up)
            _ = try await eventually { try followUp(of: person[0])[0] == expected }
            #expect(try followUp(of: person[0])[0] == expected)
            try await pause()
            #expect(window.window.firstResponder === picker)
        }
        window.close()
    }

    /// From the filter bar or the View menu.
    @Test func theFiltersAreOffWhereTheyDoNothing() {
        #expect(records.canShowOnlyOverdue && records.canIncludeArchived)
        records.includesArchived = true
        #expect(records.query.scope == .includingArchived && records.includesArchived)
        records.includesArchived = false
        #expect(records.query.scope == .active)
        records.section = .followUps
        #expect(records.canShowOnlyOverdue && !records.canIncludeArchived)
        records.section = .archive
        #expect(!records.canShowOnlyOverdue && !records.canIncludeArchived)
    }

    // MARK: The list

    @Test func theListHasWhatIsDueSoonestFirst() async throws {
        let people = try add(.person, "Next Week", "Overdue", "Far Away", "Nothing", "Archived"), org = try add(.org, "Today")
        try set(day(7), for: [people[0]])
        try set(day(-30), "Flyers", for: [people[1]])
        try set(day(8), for: [people[2]])
        try set(day(-1), for: [people[4]])
        try set(day(0), for: org)
        try vault.records.archive([people[4]])
        records.section = .followUps
        #expect(try await eventually { records.rowsSection == .followUps && records.rows.count == 3 })
        #expect(records.rows.map(\.name) == ["Overdue", "Today", "Next Week"])
        #expect(records.layout.columns.filter(\.isVisible).map(\.id.rawValue) == ["name", "kind", "followUpOn", "followUpNote", "lastContact"])
        #expect(!records.hasFilters)
        // It only counts what's overdue.
        #expect(try await eventually { records.overdueCount == 1 })
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { (try? controller(in: window).table.numberOfRows) == 3 })
        let table = try controller(in: window).table
        func text(_ column: String) -> String? {
            (table.view(atColumn: table.column(withIdentifier: .init(column)), row: 0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue
        }
        #expect(text("name") == "Overdue" && text("followUpNote") == "Flyers" && text("followUpOn")?.isEmpty == false)
        window.close()
    }

    @Test func anEmptyListSaysWhatItIsFor() async throws {
        records.section = .followUps
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.shows("Nothing to follow up on") && window.shows("overdue, or due in the next week") })
        window.close()
    }

    @Test func oneSetInQuickLogIsInTheListUntilItIsDone() async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        records.askToLog()
        let first = try logging()
        first.summary = "Chat"
        first.hasFollowUp = true
        first.followUpDay = LinkDetails.typed(day(2))
        first.followUpNote = "Flyers"
        #expect(records.save(first))
        records.sheet = nil
        try await select(person, in: .followUps)
        #expect(records.rows.map(\.followUpNote) == ["Flyers"])
        // The list reads the log, so this says when.
        #expect(records.rows[0].lastContactAt != nil)
        records.finishFollowUps()
        #expect(try await eventually { records.rows.isEmpty })
    }

    // MARK: Other lists

    /// Reading the whole log takes a moment, so a list does it only to show the column.
    @Test func lastContactIsReadOnlyWhenItShows() async throws {
        let person = try add(.person, "Sample Person")
        _ = try vault.interactions.save(LogDraft(
            details: .init(type: .call, occurredAt: Timestamp.string(from: .now), summary: "", body: ""), participants: [.record(person[0])]))
        try await select(person)
        #expect(try await eventually { records.rows.first?.lastContactAt != nil })
        records.setColumn(.lastContact, isVisible: false)
        #expect(!records.query.needsLastContact && !records.hasFilters)
        records.setColumn(.lastContact, isVisible: true)
        #expect(records.query.needsLastContact && !records.hasFilters)
        #expect(try await eventually { records.rowsQuery.needsLastContact && records.rows.first?.lastContactAt != nil })
        #expect(records.selection == Set(person))
    }

    @Test func theFilterLeavesOnlyWhatIsOverdue() async throws {
        let people = try add(.person, "Overdue", "Today", "Nothing")
        try set(day(-1), for: [people[0]])
        try set(day(0), for: [people[1]])
        try await select([])
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.shows("Overdue Follow-up") })
        records.isOnlyOverdue = true
        #expect(try await eventually { records.rows.map(\.name) == ["Overdue"] })
        #expect(records.filterCount == 1 && records.hasFilters && records.hidesMatches)
        _ = try vault.records.setFollowUp(nil, for: [people[0]])
        #expect(try await eventually { window.shows("No matches") })
        records.clearFilters()
        #expect(!records.isOnlyOverdue && !records.hasFilters)
        window.close()
    }

    /// A layout from before M4 doesn't have these, and shouldn't get wider by itself.
    @Test func anOlderLayoutHasTheNewColumnsHidden() {
        var old = RecordsModel.Section.kind(.person).layout(saved: nil)
        let new: Set<ColumnID> = [.field(.lastContact), .field(.followUpOn), .field(.followUpNote)]
        old.columns.removeAll { new.contains($0.id) }
        let layout = RecordsModel.Section.kind(.person).layout(saved: old)
        #expect(layout.columns.filter { new.contains($0.id) }.map(\.isVisible) == [false, false, false])
    }

    // MARK: A new day

    @Test func theListsCatchUpWhenTheDayChanges() async throws {
        let people = try add(.person, "Today", "In Eight Days")
        try set(day(0), for: [people[0]])
        try set(day(8), for: [people[1]])
        records.section = .followUps
        #expect(try await eventually { records.rows.map(\.name) == ["Today"] })
        records.selection = [people[0]]
        records.clearFilters()
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.shows("Follow up today") })
        #expect(records.overdueCount == 0)
        // Back has to come here and find the new day's list.
        records.open(people[1])
        records.goBack()
        #expect(records.section == .followUps)
        records.open(people[1])
        clock.now = Calendar.current.date(byAdding: .day, value: 1, to: clock.now)!
        center.post(name: .NSCalendarDayChanged, object: nil)
        #expect(try await eventually { records.overdueCount == 1 })
        records.goBack()
        #expect(try await eventually { records.rows.map(\.name) == ["Today", "In Eight Days"] })
        #expect(records.selection == [people[0]] && !records.hasFilters)
        #expect(try await eventually { window.shows("Follow-up overdue") })
        // With the list open.
        clock.now = Calendar.current.date(byAdding: .day, value: -1, to: clock.now)!
        center.post(name: .NSSystemTimeZoneDidChange, object: nil)
        #expect(try await eventually { records.rows.map(\.name) == ["Today"] && window.shows("Follow up today") })
        #expect(records.selection == [people[0]])
        window.close()
    }

    @Test func theFilterCatchesUpToo() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(0), for: person)
        try await select([])
        records.isOnlyOverdue = true
        #expect(try await eventually { records.rows.isEmpty })
        clock.now = Calendar.current.date(byAdding: .day, value: 1, to: clock.now)!
        center.post(name: .NSCalendarDayChanged, object: nil)
        #expect(try await eventually { records.rows.count == 1 })
        #expect(records.isOnlyOverdue)
    }

    // MARK: Locking

    @Test func lockingForgetsWhatWasTyped() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(-1), "Flyers", for: person)
        try await select(person)
        let entry = try #require(entry())
        #expect(try await eventually { records.overdueCount == 1 })
        records.close()
        #expect(entry.day.isEmpty && entry.note.isEmpty)
        #expect(records.overdueCount == 0 && records.sheet == nil)
        #expect(!records.save(entry))
    }

    private func locked() throws -> (RecordsModel, AppDatabase) {
        records.close()
        let database = try vault.reopenedDatabase()
        return (RecordsModel(database: database), database)
    }

    @Test func lockingKeepsWhatWasTyped() async throws {
        let people = try add(.person, "Sample Person", "Sample Two")
        try set(day(3), "Flyers", for: [people[0]])
        try await select(people)
        let entry = try #require(entry())
        entry.day = "12/"
        entry.note = "Bring fly"
        let (later, database) = try locked()
        guard case .setFollowUp(let back) = later.sheet else { return #expect(Bool(false)) }
        #expect(back.wasInterrupted && Set(back.ids) == Set(people) && back.day == "12/" && back.note == "Bring fly" && back.replaces == 1)
        // Locking again before it's finished keeps it again.
        later.close()
        guard case .setFollowUp(let again) = RecordsModel(database: database).sheet else { return #expect(Bool(false)) }
        #expect(again.note == "Bring fly")
    }

    /// Roster can lock after a follow-up is saved and before its sheet has closed.
    @Test func whatsSavedDoesntComeBackAsADraft() async throws {
        try await select(try add(.person, "Sample Person"))
        let entry = try #require(entry())
        entry.day = FollowUpDay.inAWeek.text()
        entry.note = "Bring flyers"
        #expect(records.save(entry) && records.sheet != nil)
        let (later, database) = try locked()
        #expect(later.sheet == nil)
        #expect(try DraftRepository(database).loadFollowUp() == nil)
    }

    /// Emptying the day takes off the one they have, after unlocking too.
    @Test func lockingKeepsAnEmptiedDay() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(3), "Flyers", for: person)
        try await select(person)
        try #require(entry()).day = ""
        let (later, database) = try locked()
        guard case .setFollowUp(let back) = later.sheet else { return #expect(Bool(false)) }
        #expect(back.day.isEmpty && later.save(back))
        #expect(try RecordRepository(database).record(id: person[0])?.row.followUpOn == nil)
    }

    @Test(arguments: [true, false]) func savingOrCancelingForgetsTheDraft(isSaved: Bool) async throws {
        let person = try add(.person, "Sample Person")
        try await select(person)
        let entry = try #require(entry())
        entry.day = LinkDetails.typed(day(5))
        entry.note = "Bring flyers"
        let (later, database) = try locked()
        let window = TestWindow(Host(records: later))
        #expect(try await eventually { window.shows("Roster locked before this was set.") })
        #expect(try DraftRepository(database).loadFollowUp() != nil)
        try await pause()
        try window.press(isSaved ? .enter : .escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try DraftRepository(database).loadFollowUp() == nil)
        #expect(try RecordRepository(database).record(id: person[0])?.row.followUpNote == (isSaved ? "Bring flyers" : nil))
        #expect(RecordsModel(database: database).sheet == nil)
        window.close()
    }

    @Test func anUntouchedSheetLeavesNoDraft() async throws {
        let person = try add(.person, "Sample Person")
        try set(day(3), "Flyers", for: person)
        try await select(person)
        _ = try #require(entry())
        let (later, database) = try locked()
        #expect(later.sheet == nil)
        #expect(try DraftRepository(database).loadFollowUp() == nil)
    }
}
