import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// A record's log as it's drawn.
@MainActor
struct ActivitySectionTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            DetailView(records: records).frame(width: 340, height: 1100)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func add(_ kind: RecordKind, _ names: String...) throws -> [String] {
        try names.map { try vault.records.create(kind, name: $0).id }
    }

    /// - Parameter day: How many days ago it was.
    private func log(_ summary: String, _ type: InteractionType = .call, with ids: [String], daysAgo day: Int = 0, body: String = "") throws {
        let at = Timestamp.string(from: Calendar.current.date(byAdding: .day, value: -day, to: .now)!)
        _ = try vault.interactions.save(LogDraft(
            details: InteractionDetails(type: type, occurredAt: at, summary: summary, body: body), participants: ids.map { .record($0) }))
    }

    private func window(showing id: String, of kind: RecordKind = .person) async throws -> TestWindow {
        records.section = .kind(kind)
        #expect(try await eventually { records.rows.contains { $0.id == id } })
        let window = TestWindow(Host(records: records))
        records.selection = [id]
        #expect(try await eventually { window.shows("Activity") })
        return window
    }

    private func entries(of id: String) throws -> [Interaction] { try vault.interactions.interactions(of: id) }

    // MARK: The header

    @Test func theHeaderSaysWhenTheyWereLastInTouch() async throws {
        let people = try add(.person, "Sample Person"), org = try add(.org, "Sample Org")
        let window = try await window(showing: people[0])
        #expect(window.shows("Never contacted"))
        #expect(window.shows("Nothing logged yet."))
        // Logged somewhere else, and it shows up here.
        try log("Chat", with: people + org)
        #expect(try await eventually { window.shows("Last contact: \(ShortDay.text(.now))") })
        #expect(!window.shows("Never contacted"))
        #expect(window.shows("Chat"))
        window.close()
    }

    /// Nobody gets in touch with a place, but something can still have happened there.
    @Test func onlyPeopleAndOrgsAreNeverContacted() async throws {
        let place = try add(.place, "Sample Hall")
        let window = try await window(showing: place[0], of: .place)
        #expect(!window.shows("Never contacted"))
        try log("Meeting", with: place)
        #expect(try await eventually { window.shows("Last contact: ") })
        window.close()
    }

    @Test func theHeaderShowsTheFollowUp() async throws {
        let person = try add(.person, "Sample Person")
        let today = Timestamp.day(from: .now)
        _ = try vault.records.setFollowUp(FollowUp(on: Timestamp.day(-1, after: today)!), for: person)
        let window = try await window(showing: person[0])
        func day(_ offset: Int) -> String { ShortDay.text(Timestamp.date(fromDay: Timestamp.day(offset, after: today)!)!) }
        #expect(try await eventually { window.shows("Follow-up overdue: \(day(-1))") })
        _ = try vault.records.setFollowUp(FollowUp(on: today), for: person)
        #expect(try await eventually { window.shows("Follow up today") })
        _ = try vault.records.setFollowUp(FollowUp(on: Timestamp.day(3, after: today)!), for: person)
        #expect(try await eventually { window.shows("Follow up \(day(3))") })
        _ = try vault.records.setFollowUp(nil, for: person)
        #expect(try await eventually { !window.shows("Follow up ") })
        window.close()
    }

    @Test func onlyAnOverdueFollowUpIsRed() {
        func chip(_ day: String) -> FollowUpChip { FollowUpChip(day: day, today: "2026-12-19") }
        #expect(chip("2026-12-18").isOverdue && !chip("2026-12-19").isOverdue && !chip("2026-12-20").isOverdue)
    }

    @Test func theYearShowsOnlyWhenItIsAnother() throws {
        let now = try #require(Timestamp.date(from: "2026-12-19T20:00:00.000Z"))
        #expect(!ShortDay.text(Timestamp.date(fromDay: "2026-12-03")!, now: now).contains("2026"))
        #expect(ShortDay.text(Timestamp.date(fromDay: "2025-12-03")!, now: now).contains("2025"))
    }

    // MARK: The entries

    @Test func entriesAreNewestFirstWithWhoElseWasThere() async throws {
        let people = try add(.person, "One", "Two", "Three"), org = try add(.org, "Sample Org")
        try log("Older", .meeting, with: people + org, daysAgo: 10, body: "They want to speak next time.")
        try log("Newer", .call, with: [people[0]], daysAgo: 1)
        let window = try await window(showing: people[0])
        let texts = window.texts
        let newer = try #require(texts.firstIndex { $0.contains("Newer") }), older = try #require(texts.firstIndex { $0.contains("Older") })
        #expect(newer < older)
        for text in ["Meeting", "Call", "Two", "Three", "Sample Org"] { #expect(window.shows(text), "\(text)") }
        // The notes stay folded until Drew asks.
        #expect(!window.shows("They want to speak next time."))
        try window.click("Older")
        #expect(try await eventually { window.shows("They want to speak next time.") })
        try window.click("Older")
        #expect(try await eventually { !window.shows("They want to speak next time.") })
        window.close()
    }

    @Test func clickingANameOpensItAndBackReturns() async throws {
        let people = try add(.person, "Sample One"), org = try add(.org, "Sample Org")
        try log("Chat", with: people + org)
        let window = try await window(showing: people[0])
        try window.click("Sample Org")
        #expect(records.detail?.id == org[0] && records.section == .kind(.org))
        #expect(try await eventually { window.shows("Chat") && window.shows("Sample One") })
        records.goBack()
        #expect(records.detail?.id == people[0])
        window.close()
    }

    @Test func aBigMeetingStartsWithAFewNames() async throws {
        let people = try (1...60).map { try add(.person, "Sample Person \($0)")[0] }
        try log("Assembly", .event, with: people)
        let window = try await window(showing: people[0])
        #expect(window.shows("and 56 more") && !window.shows("Sample Person 59"))
        try window.click("Assembly")
        #expect(try await eventually { window.shows("Show All 59") })
        try window.click("Show All 59")
        #expect(try await eventually { window.shows("Sample Person 59") })
        window.close()
    }

    @Test func twoPeopleWithTheSameNameCanBeToldApart() async throws {
        let people = try add(.person, "Sample One", "Jordan Sample", "Jordan Sample")
        for (number, id) in people.enumerated() { try vault.records.setText("sample\(number)@example.org", of: .email, for: [id]) }
        try log("Chat", with: people)
        let window = try await window(showing: people[0])
        #expect(window.shows("sample1@example.org") && window.shows("sample2@example.org"))
        window.close()
    }

    @Test func aLongLogStartsShort() async throws {
        let person = try add(.person, "Sample Person")
        for day in 1...25 { try log("Chat number \(day)", with: person, daysAgo: day) }
        let window = try await window(showing: person[0])
        #expect(window.shows("Chat number 20") && !window.shows("Chat number 21"))
        try window.click("Show All 25")
        #expect(try await eventually { window.shows("Chat number 25") })
        #expect(!window.shows("Show All"))
        window.close()
    }

    @Test func fiveHundredEntriesOpenQuickly() async throws {
        let person = try add(.person, "Sample Person")
        for day in 1...500 { try log("Chat number \(day)", with: person, daysAgo: day) }
        let window = try await window(showing: person[0])
        records.selection = []
        window.window.layoutIfNeeded()
        let start = ContinuousClock.now
        records.selection = [person[0]]
        try await Task.sleep(for: .milliseconds(1))
        window.window.layoutIfNeeded()
        window.window.displayIfNeeded()
        let took = ContinuousClock.now - start
        #expect(window.shows("Show All 500"))
        #expect(took < .milliseconds(500), "\(took)")
        window.close()
    }

    @Test func aBigEventOpensQuickly() async throws {
        let people = try (1...300).map { try add(.person, "Sample Person \($0)")[0] }, event = try add(.event, "Sample Event")
        try log("Assembly", .event, with: people + event)
        let window = try await window(showing: event[0], of: .event)
        records.selection = []
        window.window.layoutIfNeeded()
        let start = ContinuousClock.now
        records.selection = Set(event)
        try await Task.sleep(for: .milliseconds(1))
        window.window.layoutIfNeeded()
        window.window.displayIfNeeded()
        let took = ContinuousClock.now - start
        #expect(window.shows("and 297 more"))
        #expect(took < .milliseconds(500), "\(took)")
        window.close()
    }

    @Test func theLogButtonStartsWithThisRecord() async throws {
        let person = try add(.person, "Sample Person")
        let window = try await window(showing: person[0])
        try window.click("Log")
        guard case .log(let logging) = records.sheet else { return #expect(Bool(false)) }
        #expect(logging.chips.map(\.name) == ["Sample Person"])
        window.close()
    }

    // MARK: Changing them

    @Test(arguments: [0, 1]) func anEntryIsEditedFromEitherSide(side: Int) async throws {
        let ids = try add(.person, "Sample One") + add(.org, "Sample Org")
        try log("Chat", with: ids)
        let window = try await window(showing: ids[side], of: side == 0 ? .person : .org)
        records.askToEdit(records.activity[0])
        #expect(try await eventually { window.focus?.hasPrefix("Like") == true && window.shows("Edit Entry") })
        // An entry's follow-up and attendees aren't part of it.
        #expect(!window.shows("Set a follow-up"))
        try window.type("Longer chat")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.commandReturn)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { window.shows("Longer chat") })
        #expect(try entries(of: ids[1 - side]).map(\.details.summary) == ["Longer chat"])
        window.close()
    }

    @Test func deletingAsksFirstAndCanBeUndone() async throws {
        let ids = try add(.person, "Sample One", "Sample Two") + add(.org, "Sample Org")
        try log("Chat", with: ids)
        let window = try await window(showing: ids[0])
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        records.askToDelete(records.activity[0])
        #expect(try await eventually { window.shows("Delete “Chat”?") })
        #expect(window.shows("It comes off everyone who was there: Sample One, Sample Org, and Sample Two."), "\(window.texts)")
        // Return is the safe answer.
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.activity.count == 1)

        records.askToDelete(records.activity[0])
        #expect(try await eventually { window.shows("Delete “Chat”?") })
        try window.click("Delete Entry")
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { records.activity.isEmpty && window.shows("Never contacted") })
        #expect(try entries(of: ids[2]).isEmpty)
        #expect(undo.undoActionName == "Delete Entry")
        undo.undo()
        #expect(records.activity.map(\.details.summary) == ["Chat"])
        #expect(try entries(of: ids[2]).count == 1)
        #expect(records.selection == [ids[0]])
        window.close()
    }

    @Test func theQuestionNamesOnlyAFewOfMany() async throws {
        let people = try (1...30).map { try add(.person, "Sample Person \($0)")[0] }
        try log("", .meeting, with: people)
        let window = try await window(showing: people[0])
        records.askToDelete(records.activity[0])
        #expect(try await eventually { window.shows("Delete “Meeting”?") })
        #expect(window.shows("and 26 more"))
        window.close()
    }

    // MARK: With the keyboard

    @Test func editActivityNeedsNoMouse() async throws {
        let person = try add(.person, "Sample One"), org = try add(.org, "Sample Org")
        #expect(!records.canEditActivity)
        try log("Older", with: person + org, daysAgo: 3)
        try log("Newer", with: person)
        let window = try await window(showing: person[0])
        #expect(records.canEditActivity)
        records.askToEditActivity()
        #expect(try await eventually { window.shows("Edit Activity") && window.window.attachedSheet?.firstResponder is NSTableView })
        try window.press(.down)
        try await Task.sleep(for: .milliseconds(100))
        try window.press(.enter)
        #expect(try await eventually { window.shows("Edit Entry") })
        guard case .log(let logging) = records.sheet else { return #expect(Bool(false)) }
        #expect(logging.summary == "Older" && logging.chips.count == 2)
        records.sheet = nil
        #expect(try await eventually { window.window.attachedSheet == nil })

        records.askToEditActivity()
        #expect(try await eventually { window.window.attachedSheet?.firstResponder is NSTableView })
        try await Task.sleep(for: .milliseconds(100))
        try window.press(.delete)
        #expect(try await eventually { window.shows("Delete “Newer”?") })
        window.close()
    }

    // MARK: Locking

    @Test func lockingForgetsTheLog() async throws {
        let person = try add(.person, "Sample Person")
        try log("Chat", with: person)
        let window = try await window(showing: person[0])
        #expect(records.activity.count == 1)
        records.close()
        #expect(records.activity.isEmpty)
        window.close()
    }
}
