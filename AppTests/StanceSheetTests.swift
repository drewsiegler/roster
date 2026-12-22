import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Set Stance, when Roster locks or when it needs an issue.
@MainActor
struct StanceSheetTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let ada: String, org: String, rent: String, transit: String

    init() throws {
        vault = try TestVault()
        (ada, org) = (try vault.records.create(.person, name: "Ada").id, try vault.records.create(.org, name: "Example Org").id)
        (rent, transit) = (try vault.records.create(.issue, name: "Rent").id, try vault.records.create(.issue, name: "Transit").id)
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            Color.clear.frame(width: 500, height: 500).sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func entry(in records: RecordsModel) -> StanceEntry? { if case .setStance(let entry) = records.sheet { entry } else { nil } }

    private func open(on issue: String?) async throws -> StanceEntry {
        records.section = .kind(.person)
        #expect(try await eventually { records.rows.count == 1 && records.issues.count == 2 })
        records.selection = [ada]
        records.askForStance(on: issue)
        return try #require(entry(in: records))
    }

    /// Locks, and unlocks again after `change`.
    private func locked(_ change: (AppDatabase) throws -> Void = { _ in }) throws -> (RecordsModel, AppDatabase) {
        records.close()
        let database = try vault.reopenedDatabase()
        try change(database)
        return (RecordsModel(database: database), database)
    }

    // MARK: A new issue

    @Test func aNewIssueIsMadeWithTheKeyboard() async throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        let entry = try await open(on: nil)
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.shows("Set Stance") })
        #expect(entry.choice == .none && !window.shows("Like Rent Stabilization"))
        try await Task.sleep(for: .milliseconds(80))
        // N for New Issue….
        try window.press(letter: "n")
        #expect(try await eventually { entry.choice == .new })
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(80))
        try window.type("Library Hours")
        #expect(try await eventually { entry.newIssue == "Library Hours" }, "\(entry.newIssue)")
        #expect(!window.isEnabled("Set"))
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.down)
        #expect(try await eventually { entry.level == .activeAlly && window.isEnabled("Set") })
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil && records.issues.count == 3 })
        let made = try #require(records.issues.first { $0.name == "Library Hours" })
        #expect(try vault.stances.current(on: made.id) == [ada: .activeAlly])
        #expect(undo.undoActionName == "Stance")
        // The next one is probably about the same issue.
        records.askForStance()
        #expect(self.entry(in: records)?.issueID == made.id)
        records.sheet = nil
        // One undo takes back both.
        undo.undo()
        #expect(try await eventually { records.issues.count == 2 })
        #expect(try vault.stances.history(of: ada).isEmpty)
        undo.redo()
        #expect(try vault.stances.current(on: made.id) == [ada: .activeAlly])
        window.close()
    }

    @Test func aBlankNameCantBeSet() async throws {
        let entry = try await open(on: rent)
        entry.choice = .new
        #expect(entry.issueID == nil && entry.level == nil && entry.now == nil)
        entry.level = .ally
        #expect(!entry.canSet)
        entry.newIssue = "  "
        #expect(!entry.canSet && !records.save(entry))
        entry.newIssue = "Library Hours"
        #expect(entry.canSet)
        // Choosing one that's there goes back to where everyone stands on it.
        entry.choice = .issue(rent)
        #expect(entry.issueID == rent && entry.level == nil && entry.now == "Now: Unknown" && !entry.canSet)
    }

    @Test func anIssueInTheArchiveIsntMadeAgain() async throws {
        try vault.records.archive([transit])
        let entry = try await open(on: rent)
        entry.choice = .new
        entry.newIssue = "transit"
        entry.level = .ally
        #expect(!records.save(entry))
        #expect(entry.complaint == "An issue with that name is in the Archive. Restore it first, or use another name.")
        entry.newIssue = "Transit Fares"
        #expect(entry.complaint == nil && records.save(entry))
    }

    @Test func withNoIssuesItStartsOnNewIssue() async throws {
        try vault.records.archive([rent, transit])
        try vault.records.deleteForever([rent])
        records.section = .kind(.person)
        #expect(try await eventually { records.rows.count == 1 && records.issues.map(\.id) == [transit] })
        records.selection = [ada]
        records.askForStance()
        let entry = try #require(entry(in: records)), window = TestWindow(Host(records: records))
        #expect(entry.issues.isEmpty && entry.choice == .new)
        #expect(try await eventually { window.shows("Set Stance") })
        // The cursor is in the name already.
        try await Task.sleep(for: .milliseconds(80))
        try window.type("Library Hours")
        #expect(try await eventually { entry.newIssue == "Library Hours" })
        window.close()
    }

    @Test func lockingKeepsANewIssuesName() async throws {
        let entry = try await open(on: rent)
        entry.choice = .new
        entry.newIssue = "Library Ho"
        entry.level = .ally
        let (later, _) = try locked()
        #expect(entry.newIssue.isEmpty && entry.choice == .none)
        let back = try #require(self.entry(in: later))
        #expect(back.choice == .new && back.newIssue == "Library Ho" && back.level == .ally)
    }

    // MARK: Locking

    @Test func lockingKeepsWhatWasTyped() async throws {
        try vault.stances.set(.neutral, on: rent, for: [ada], day: "2026-01-05")
        let entry = try await open(on: rent)
        entry.level = .ally
        entry.day = "12/"
        entry.note = "Signed the le"
        let (later, database) = try locked()
        #expect(entry.note.isEmpty && entry.day.isEmpty && entry.issueID == nil && entry.issues.isEmpty)
        let back = try #require(self.entry(in: later))
        #expect(back.wasInterrupted && back.ids == [ada] && back.issueID == rent && back.level == .ally)
        #expect(back.day == "12/" && back.note == "Signed the le")
        #expect(back.now == "Now: Neutral" && back.issues.map(\.id) == [rent, transit])
        // Locking again before it's finished keeps it again.
        later.close()
        #expect(try #require(self.entry(in: RecordsModel(database: database))).note == "Signed the le")
    }

    /// Roster can lock after a stance is saved and before its sheet has closed.
    @Test func whatsSavedDoesntComeBackAsADraft() async throws {
        let entry = try await open(on: rent)
        entry.level = .ally
        entry.note = "Signed the letter"
        #expect(records.save(entry) && records.sheet != nil)
        let (later, database) = try locked()
        #expect(later.sheet == nil)
        #expect(try DraftRepository(database).loadStance() == nil)
    }

    @Test(arguments: [true, false]) func savingOrCancelingForgetsTheDraft(isSaved: Bool) async throws {
        let entry = try await open(on: rent)
        entry.level = .ally
        entry.note = "Signed the letter"
        let (later, database) = try locked()
        let window = TestWindow(Host(records: later))
        #expect(try await eventually { window.shows("Roster locked before this was set.") })
        #expect(try DraftRepository(database).loadStance() != nil)
        try await Task.sleep(for: .milliseconds(80))
        try window.press(isSaved ? .enter : .escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try DraftRepository(database).loadStance() == nil)
        #expect(try StanceRepository(database).history(of: ada).map(\.note) == (isSaved ? ["Signed the letter"] : []))
        #expect(RecordsModel(database: database).sheet == nil)
        window.close()
    }

    @Test func aDraftForADeletedIssueAsksForOne() async throws {
        let entry = try await open(on: rent)
        entry.level = .ally
        entry.note = "Signed the letter"
        let (later, _) = try locked {
            try RecordRepository($0).archive([rent])
            try RecordRepository($0).deleteForever([rent])
        }
        let back = try #require(self.entry(in: later))
        #expect(back.issueID == nil && back.level == nil && back.note == "Signed the letter" && back.issues.map(\.id) == [transit])
    }

    /// The Spectrum of an issue in the Archive can still be open.
    @Test func aDraftKeepsAnArchivedIssue() async throws {
        let entry = try await open(on: rent)
        entry.note = "Signed the letter"
        let (later, _) = try locked { try RecordRepository($0).archive([rent, transit]) }
        let back = try #require(self.entry(in: later))
        #expect(back.issueID == rent && back.issues.map(\.id) == [rent])
    }

    @Test func anUntouchedSheetLeavesNoDraft() async throws {
        try vault.stances.set(.neutral, on: rent, for: [ada], day: "2026-01-05")
        _ = try await open(on: rent)
        let (later, database) = try locked()
        #expect(later.sheet == nil)
        #expect(try DraftRepository(database).loadStance() == nil)
    }
}
