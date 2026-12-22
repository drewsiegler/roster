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
