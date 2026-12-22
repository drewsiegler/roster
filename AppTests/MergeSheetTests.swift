import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Merge…, which only Drew can start.
@MainActor
struct MergeSheetTests {
    private let vault: TestVault
    private let records: RecordsModel
    /// The same person twice, and someone else.
    private let a: String, b: String, other: String

    init() throws {
        vault = try TestVault()
        a = try vault.records.create(.person, name: "Jordan Lee").id
        b = try vault.records.create(.person, name: "Jordan Lee").id
        other = try vault.records.create(.person, name: "Sam Roe").id
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func select(_ ids: [String], in section: RecordsModel.Section = .kind(.person)) async throws {
        records.section = section
        #expect(try await eventually { Set(ids).isSubset(of: records.rows.map(\.id)) })
        records.selection = Set(ids)
    }

    private var entry: MergeEntry? { if case .merge(let entry) = records.sheet { entry } else { nil } }

    private func undoManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        records.undoManager = manager
        return manager
    }

    private func window(merging ids: [String], in section: RecordsModel.Section = .kind(.person)) async throws -> TestWindow {
        try await select(ids, in: section)
        let window = TestWindow(Host(records: records))
        records.askToMerge()
        #expect(try await eventually { window.window.attachedSheet != nil && window.shows("Merge") })
        return window
    }

    /// The buttons have to stay on the screen of a small laptop.
    @Test func manyDifferencesScroll() async throws {
        for number in 1...25 {
            let field = try vault.fields.add(CustomField(kind: .person, name: "Column \(number)", type: .text))
            for id in [a, b] { _ = try vault.fields.set(id, of: field.id, for: [id]) }
        }
        let window = try await window(merging: [a, b])
        let count = try #require(entry?.preview?.conflicts.count)
        #expect(count >= 25 && window.shows("They differ in \(count) places."))
        #expect(try #require(window.window.attachedSheet).frame.height < 700)
        window.close()
    }

    @Test func itSaysWhereWhatDrewReplacesGoes() async throws {
        for (id, pronouns) in [(a, "she/her"), (b, "they/them")] { _ = try vault.records.setText(pronouns, of: .pronouns, for: [id]) }
        let window = try await window(merging: [a, b])
        let entry = try #require(entry), conflict = try #require(entry.preview?.conflicts.first { $0.column == .field(.pronouns) })
        entry.kept = a
        try await Task.sleep(for: .milliseconds(100))
        #expect(!window.shows("What you replace"))
        entry.choose(b, for: conflict)
        #expect(try await eventually { window.shows("What you replace on Jordan Lee goes in its notes.") })
        window.close()
    }

    @Test func onlyTwoToTenOfOneKindCanBeMerged() async throws {
        let org = try vault.records.create(.org, name: "Example Org").id
        try await select([a])
        #expect(!records.canMerge)
        records.askToMerge()
        #expect(records.sheet == nil)
        try await select([a, b, other])
        #expect(records.canMerge)
        let many = try (0..<8).map { try vault.records.create(.person, name: "Person \($0)").id }
        try await select([a, b] + many)
        #expect(records.canMerge)
        try await select([a, b, other] + many)
        #expect(!records.canMerge)
        records.section = .recent
        #expect(try await eventually { records.rows.contains { $0.id == org } })
        records.selection = [a, org]
        #expect(!records.canMerge)
        try vault.records.archive([a, b])
        try await select([a, b], in: .archive)
        #expect(try await eventually { records.rows.filter { $0.archivedAt != nil }.count == 2 })
        #expect(!records.canMerge)
    }

    @Test func theSheetShowsOnlyWhatTheyDisagreeOn() async throws {
        try vault.records.setText("she/her", of: .pronouns, for: [a])
        try vault.records.setText("they/them", of: .pronouns, for: [b])
        try vault.records.setText("1 Example St", of: .address, for: [a, b])
        let window = try await window(merging: [a, b])
        // Both were made in the same moment, so which is suggested comes down to their IDs.
        entry?.kept = a
        #expect(try await eventually { window.value("Pronouns") == "she/her" })
        #expect(window.shows("Merge 2 People") && window.shows("Pronouns") && !window.shows("Address"))
        #expect(window.value("Pronouns") == "she/her")
        #expect(window.shows("The other one goes to the Archive"))
        try window.press(.escape)
        #expect(try await eventually { records.sheet == nil })
        #expect(try vault.records.record(id: b)?.archivedAt == nil)
        window.close()
    }

    @Test func changingWhichIsKeptStartsTheChoicesOver() async throws {
        try vault.records.setText("she/her", of: .pronouns, for: [a])
        try vault.records.setText("they/them", of: .pronouns, for: [b])
        try await select([a, b])
        records.askToMerge()
        let entry = try #require(entry)
        let conflict = try #require(entry.preview?.conflicts.first)
        // Both have as much filled in, and they can be made in the same millisecond, so either may be suggested.
        let suggested = entry.merge.kept, other = suggested == a ? b : a
        #expect(entry.choice(for: conflict) == suggested)
        entry.choose(other, for: conflict)
        #expect(entry.choice(for: conflict) == other)
        entry.kept = other
        #expect(entry.choice(for: conflict) == other && entry.merge.choices.isEmpty)
        entry.kept = suggested
        #expect(entry.choice(for: conflict) == suggested)
    }

    @Test func returnMergesAndUndoBringsThemBack() async throws {
        try vault.records.setText("they/them", of: .pronouns, for: [b])
        try vault.records.setText("she/her", of: .pronouns, for: [a])
        let undo = undoManager()
        let window = try await window(merging: [a, b])
        try #require(entry).kept = a
        try #require(entry).choose(b, for: try #require(entry?.preview?.conflicts.first))
        try window.press(.enter)
        #expect(try await eventually { records.sheet == nil })
        #expect(try vault.records.record(id: a)?.pronouns == "they/them")
        #expect(try vault.records.record(id: b)?.archivedAt != nil)
        #expect(records.selection == [a])
        #expect(try await eventually { !records.rows.contains { $0.id == b } })
        #expect(undo.undoActionName == "Merge")
        undo.undo()
        #expect(try vault.records.record(id: b)?.archivedAt == nil)
        #expect(try vault.records.record(id: a)?.pronouns == "she/her")
        #expect(try await eventually { records.selection == [a, b] })
        window.close()
    }

    @Test func theKeyboardChoosesWhichIsKept() async throws {
        try vault.records.setText("b@example.org", of: .email, for: [b])
        let window = try await window(merging: [a, b])
        #expect(entry?.merge.kept == b)
        // The two have the same name, so they can be in either order.
        let order = try #require(entry?.preview?.records.map(\.id))
        try window.press(order.firstIndex(of: a)! < order.firstIndex(of: b)! ? .up : .down)
        #expect(try await eventually { entry?.merge.kept == a })
        try window.press(.enter)
        #expect(try await eventually { records.sheet == nil })
        #expect(try vault.records.record(id: b)?.archivedAt != nil)
        window.close()
    }

    @Test func theIssuesColumnsAndFiltersFollowAMerge() async throws {
        let rent = try vault.records.create(.issue, name: "Rent").id, rents = try vault.records.create(.issue, name: "Rents").id
        try vault.stances.set(.ally, on: rents, for: [a])
        #expect(try await eventually { records.issue(rents) != nil })
        records.setShown(true, .stance(rents), in: .person)
        records.setShown(true, .stance(rent), in: .org)
        records.setShown(true, .stance(rents), in: .org)
        let filter = StanceFilter(issueID: rents, levels: [.ally])
        records.history.leave(.init(section: .kind(.person), query: RecordQuery(kind: .person, stanceFilters: [filter]), searchText: "", selection: []))
        try await select([rent, rents], in: .kind(.issue))
        records.askToMerge()
        try #require(entry).kept = rent
        #expect(records.save(try #require(entry)))
        #expect(records.isShown(.stance(rent), in: .person) && !records.isShown(.stance(rents), in: .person))
        #expect(records.isShown(.stance(rent), in: .org) && !records.isShown(.stance(rents), in: .org))
        #expect(records.history.back.last?.query.stanceFilters.map(\.issueID) == [rent])
        records.section = .kind(.person)
        #expect(try await eventually { records.stanceLevels[rent]?[a] == .ally })
    }

    @Test func lockingClosesItAndForgetsTheRecords() async throws {
        try await select([a, b])
        records.askToMerge()
        let entry = try #require(entry)
        #expect(entry.preview?.records.count == 2)
        records.close()
        #expect(records.sheet == nil && entry.preview == nil)
    }

    @Test func aMergeThatCantBeDoneSaysWhy() async throws {
        try await select([a, b])
        records.askToMerge()
        let entry = try #require(entry)
        try vault.records.archive([b])
        #expect(!records.save(entry))
        #expect(entry.complaint == "One of them is in the Archive now. Restore it to merge it.")
        #expect(records.problem == nil)
    }
}
