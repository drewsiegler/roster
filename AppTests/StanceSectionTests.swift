import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// A record's stances as they're drawn, and the sheets that change them.
@MainActor
struct StanceSectionTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let ada: String, org: String, rent: String, transit: String
    private let today = Timestamp.day(from: .now)

    init() throws {
        vault = try TestVault()
        (ada, org) = (try vault.records.create(.person, name: "Ada").id, try vault.records.create(.org, name: "Example Org").id)
        (rent, transit) = (try vault.records.create(.issue, name: "Rent").id, try vault.records.create(.issue, name: "Transit").id)
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            DetailView(records: records).frame(width: 340, height: 1100)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func window(showing id: String, of kind: RecordKind = .person) async throws -> TestWindow {
        records.section = .kind(kind)
        #expect(try await eventually { records.rows.contains { $0.id == id } })
        let window = TestWindow(Host(records: records))
        records.selection = [id]
        #expect(try await eventually { window.shows("Activity") })
        return window
    }

    private func pause() async throws { try await Task.sleep(for: .milliseconds(80)) }
    private func day(_ days: Int) -> String { Timestamp.day(days, after: today)! }
    private func short(_ day: String) -> String { ShortDay.text(Timestamp.date(fromDay: day)!) }
    private func history(_ id: String? = nil) throws -> [Stance] { try vault.stances.history(of: id ?? ada) }
    private var entry: StanceEntry? { if case .setStance(let entry) = records.sheet { entry } else { nil } }

    private func undoManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        records.undoManager = manager
        return manager
    }

    // MARK: The section

    @Test func eachIssueShowsWhereTheyStandNow() async throws {
        try vault.stances.set(.neutral, on: rent, for: [ada], day: day(-40))
        try vault.stances.set(.ally, on: rent, for: [ada], note: "Signed the letter", day: day(-3))
        try vault.stances.set(.activeOpponent, on: transit, for: [ada], day: day(-1))
        let window = try await window(showing: ada)
        for text in ["Stances", "Rent", short(day(-3)), "Signed the letter", "Transit"] { #expect(window.shows(text), "\(text)") }
        #expect(window.value("Stance on Rent") == "Ally" && window.value("Stance on Transit") == "Active opponent")
        // The history stays folded until Drew asks.
        #expect(!window.shows("Neutral") && !window.shows(short(day(-40))))
        try window.click("Rent")
        #expect(try await eventually { window.shows("Neutral") && window.shows(short(day(-40))) })
        // Newest first.
        let texts = window.texts
        #expect(try #require(texts.lastIndex { $0.contains(short(day(-3))) }) < #require(texts.firstIndex { $0.contains(short(day(-40))) }))
        try window.click("Rent")
        #expect(try await eventually { !window.shows("Neutral") })
        window.close()
    }

    @Test func onlyPeopleAndOrgsHaveThem() async throws {
        let place = try vault.records.create(.place, name: "Hall").id
        let window = try await window(showing: place, of: .place)
        #expect(!window.shows("Stances") && !records.canSetStance && !records.canEditStances)
        records.askForStance()
        #expect(records.sheet == nil)
        window.close()
        let other = try await self.window(showing: org, of: .org)
        #expect(other.shows("Stances") && other.shows("No stances yet.") && records.canSetStance)
        other.close()
    }

    /// Whatever happens to the issue, or is set somewhere else, shows up here.
    @Test func itKeepsUp() async throws {
        let window = try await window(showing: ada)
        try vault.stances.set(.opponent, on: rent, for: [ada])
        #expect(try await eventually { window.value("Stance on Rent") == "Opponent" })
        _ = try vault.records.setText("Rent Control", of: .name, for: [rent])
        #expect(try await eventually { window.shows("Rent Control") })
        _ = try vault.records.archive([rent])
        #expect(try await eventually { window.shows("Rent Control, archived") && window.shows("Rent Control") })
        try vault.records.deleteForever([rent])
        #expect(try await eventually { window.shows("No stances yet.") && records.stances.isEmpty })
        window.close()
    }

    // MARK: Set Stance

    @Test func aStanceIsSetWithTheKeyboard() async throws {
        let undo = undoManager()
        let window = try await window(showing: ada)
        try window.click("Stance")
        #expect(try await eventually { window.shows("Set Stance") })
        let entry = try #require(entry)
        #expect(entry.issueID == nil && entry.level == nil && !window.isEnabled("Set"))
        try await pause()
        // T for Transit.
        try window.press(letter: "t")
        #expect(try await eventually { entry.issueID == transit })
        try await pause()
        try window.press(.tab)
        try await pause()
        try window.press(.down)
        try window.press(.down)
        #expect(try await eventually { entry.level == .ally && window.isEnabled("Set") }, "\(String(describing: entry.level))")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil && window.value("Stance on Transit") == "Ally" })
        #expect(try history().map(\.level) == [.ally] && history()[0].recordedOn == today && history()[0].issue.id == transit)
        #expect(undo.undoActionName == "Stance")
        undo.undo()
        #expect(try history().isEmpty)
        undo.redo()
        #expect(try history().map(\.level) == [.ally])
        // The next one is probably about the same issue.
        records.askForStance()
        #expect(self.entry?.issueID == transit && self.entry?.level == .ally)
        window.close()
    }

    @Test func aDateAndANoteAreKept() async throws {
        let window = try await window(showing: ada)
        records.askForStance(on: rent)
        let entry = try #require(entry)
        #expect(try await eventually { window.shows("Set Stance") })
        #expect(entry.issueID == rent)
        entry.level = .ally
        entry.day = TypedDate.text(.now.addingTimeInterval(3 * 86_400), isDay: true)
        #expect(!records.save(entry))
        #expect(entry.complaint == "That day hasn’t come yet. A stance can’t be dated after today.")
        #expect(try await eventually { window.shows("That day hasn’t come yet.") })
        entry.day = "soon"
        #expect(entry.complaint == nil)
        #expect(!records.save(entry) && entry.complaint?.hasPrefix("Type a date like ") == true)
        entry.day = LinkDetails.typed(day(-10))
        entry.note = "At the hearing"
        #expect(records.save(entry))
        #expect(try history().map(\.note) == ["At the hearing"] && history()[0].recordedOn == day(-10))
        window.close()
    }

    /// The history would have the same thing twice.
    @Test func theSameStanceNeedsANote() async throws {
        try vault.stances.set(.ally, on: rent, for: [ada])
        let window = try await window(showing: ada)
        records.askForStance(on: rent)
        let entry = try #require(entry)
        #expect(entry.level == .ally)
        #expect(!records.save(entry) && entry.complaint == "That’s their stance already. Add a note to record it again.")
        entry.note = "Still with us"
        #expect(entry.complaint == nil && records.save(entry))
        #expect(try history().count == 2)
        window.close()
    }

    @Test func manyAtOnce() async throws {
        let undo = undoManager()
        let ben = try vault.records.create(.person, name: "Ben").id
        try vault.stances.set(.ally, on: rent, for: [ada])
        #expect(try await eventually { records.rows.count == 2 })
        records.selection = [ada, ben]
        #expect(records.canSetStance && !records.canEditStances)
        records.askForStance(on: rent)
        let entry = try #require(entry)
        // They don't share one.
        #expect(entry.level == nil && entry.now == "Now: 1 ally, 1 unknown")
        entry.level = .neutral
        #expect(records.save(entry))
        #expect(try vault.stances.current(on: rent) == [ada: .neutral, ben: .neutral])
        undo.undo()
        #expect(try vault.stances.current(on: rent) == [ada: .ally])
        #expect(records.selection == [ada, ben])
    }

    @Test func thereHasToBeAnIssue() async throws {
        try vault.records.archive([rent, transit])
        try vault.records.deleteForever([rent])
        let window = try await window(showing: ada)
        #expect(try await eventually { records.issues.map(\.id) == [transit] })
        records.askForStance()
        #expect(try await eventually { window.shows("There are no issues yet.") && !window.isEnabled("Set") })
        #expect(entry?.issues.isEmpty == true)
        window.close()
    }

    // MARK: The history

    @Test func aMistakeIsDeletedWithTheKeyboard() async throws {
        let undo = undoManager()
        try vault.stances.set(.neutral, on: rent, for: [ada], day: day(-20))
        try vault.stances.set(.activeOpponent, on: rent, for: [ada], note: "Wrong Ada", day: day(-2))
        let window = try await window(showing: ada)
        #expect(records.canEditStances)
        records.askToEditStances()
        #expect(try await eventually { window.shows("Edit Stances") })
        try await pause()
        try window.press(.delete)
        #expect(try await eventually { window.shows("Delete “Active opponent” from the history?") })
        #expect(window.shows("Their stance on “Rent” goes back to Neutral."))
        // Return is Cancel.
        try window.press(.enter)
        #expect(try await eventually { records.sheet == nil })
        #expect(try history().count == 2)
        records.askToDelete(try history()[0])
        #expect(try await eventually { window.shows("Delete “Active opponent” from the history?") })
        try window.click("Delete Stance")
        #expect(try await eventually { try history().map(\.level) == [.neutral] })
        #expect(undo.undoActionName == "Stance")
        undo.undo()
        #expect(try history().map(\.note) == ["Wrong Ada", nil])
        window.close()
    }

    /// Every part of the history takes a right-click, with nothing between the lines that ignores it.
    @Test func aMistakeIsDeletedWithTheMouse() async throws {
        try vault.stances.set(.neutral, on: rent, for: [ada], note: "At the hearing", day: day(-20))
        try vault.stances.set(.ally, on: rent, for: [ada], day: day(-9))
        try vault.stances.set(.activeOpponent, on: rent, for: [ada], day: day(-2))
        let window = try await window(showing: ada)
        try window.click("Rent")
        #expect(try await eventually { window.shows("At the hearing") })
        try await pause()
        // The current stance is also the name of the pop-up's choice, so its date finds the first line.
        let first = try #require(window.frame(of: short(day(-2)))), last = try #require(window.frame(of: "At the hearing"))
        for y in stride(from: last.minY + 1, through: first.maxY - 1, by: 1) {
            #expect(try window.menu(at: CGPoint(x: last.minX + 5, y: y)) == ["Delete from History…"], "\(first.maxY - y) points down")
        }
        let name = try #require(window.frame(of: "Rent"))
        #expect(try window.menu(at: CGPoint(x: name.midX, y: name.midY)) == ["Set Stance…", "Open Issue"])
        window.close()
    }

    @Test func theQuestionSaysWhatChanges() async throws {
        try vault.stances.set(.neutral, on: rent, for: [ada], day: day(-20))
        try vault.stances.set(.ally, on: rent, for: [ada], day: day(-2))
        try vault.stances.set(.ally, on: transit, for: [ada])
        _ = try await window(showing: ada)
        func effect(_ index: Int) throws -> String { records.effectOfDeleting(records.stances[index]) }
        #expect(records.stances.map(\.issue.name) == ["Transit", "Rent", "Rent"])
        #expect(try effect(0) == "It’s the only one, so their stance on “Transit” will be Unknown.")
        #expect(try effect(1) == "Their stance on “Rent” goes back to Neutral.")
        #expect(try effect(2) == "Their stance on “Rent” stays Ally.")
    }

    /// From the list, Return records a new one on the same issue.
    @Test func returnInTheListSetsANewOne() async throws {
        try vault.stances.set(.ally, on: transit, for: [ada])
        let window = try await window(showing: ada)
        records.askToEditStances()
        #expect(try await eventually { window.shows("Edit Stances") })
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { entry?.issueID == transit && window.shows("Set Stance") })
        window.close()
    }

    // MARK: Locking

    @Test func lockingLeavesNothingBehind() async throws {
        try vault.stances.set(.ally, on: rent, for: [ada])
        _ = try await window(showing: ada)
        records.askForStance(on: rent)
        let entry = try #require(entry)
        entry.note = "Half typed"
        entry.level = .opponent
        records.close()
        #expect(records.sheet == nil && records.stances.isEmpty && records.issues.isEmpty && records.stanceLevels.isEmpty)
        #expect(entry.note == "" && entry.issues.isEmpty && entry.now == nil)
        #expect(!records.save(entry))
        #expect(try history().map(\.level) == [.ally])
    }
}
