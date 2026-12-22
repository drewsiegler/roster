import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Find Duplicates… only makes a list. Nothing is merged unless Drew merges it.
@MainActor
struct DuplicatesSheetTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let a: String, b: String

    init() throws {
        vault = try TestVault()
        a = try vault.records.create(.person, name: "Jordan Lee").id
        b = try vault.records.create(.person, name: "Lee, Jordan").id
        _ = try vault.records.create(.person, name: "Sam Roe")
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private var list: DuplicatesList? { if case .duplicates(let list) = records.sheet { list } else { nil } }
    private var merging: MergeEntry? { if case .merge(let entry) = records.sheet { entry } else { nil } }

    private func undoManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        records.undoManager = manager
        return manager
    }

    private func window() async throws -> TestWindow {
        let window = TestWindow(Host(records: records))
        records.askToFindDuplicates()
        #expect(try await eventually { window.window.attachedSheet != nil && window.shows("Find Duplicates") })
        return window
    }

    @Test func itLooksAmongTheKindShowing() throws {
        let union = try vault.records.create(.org, name: "Example Union").id, unions = try vault.records.create(.org, name: "EXAMPLE UNION").id
        records.askToFindDuplicates()
        #expect(list?.kind == .person && list?.groups.map { Set($0.ids) } == [[a, b]])
        records.sheet = nil
        records.section = .kind(.org)
        records.askToFindDuplicates()
        #expect(list?.kind == .org && list?.groups.map { Set($0.ids) } == [[union, unions]])
        list?.kind = .person
        #expect(list?.groups.map { Set($0.ids) } == [[a, b]])
        #expect(list?.selection == list?.groups.first?.id)
    }

    @Test func itSaysWhenThereAreNone() async throws {
        try vault.records.archive([b])
        let window = try await window()
        #expect(window.shows("No likely duplicates among people."))
        try window.press(.escape)
        #expect(try await eventually { records.sheet == nil })
        window.close()
    }

    /// The merge writes in the notes of the record that's open, which isn't Drew typing in them.
    @Test(arguments: [true, false]) func undoingAMergeIsOneStep(_ isKeptOpen: Bool) throws {
        let undo = undoManager()
        _ = try vault.records.setNotes("Own notes", for: a)
        _ = try vault.records.setNotes("Wants a ride", for: b)
        records.selection = [isKeptOpen ? a : b]
        records.askToFindDuplicates()
        records.askToMerge(try #require(list))
        let entry = try #require(merging)
        entry.kept = a
        #expect(records.save(entry))
        records.leave(entry)
        records.sheet = nil
        #expect(try vault.records.record(id: a)?.notes.contains("Wants a ride") == true)
        records.selection = []
        #expect(undo.undoActionName == RecordsModel.mergeChange)
        undo.undo()
        #expect(try vault.records.record(id: a)?.notes == "Own notes" && vault.records.record(id: b)?.archivedAt == nil)
        #expect(!undo.canUndo)
    }

    /// Notes typed just before are a step of their own, from before the merge.
    @Test func notesTypedBeforeAMergeAreUndoneAfterIt() throws {
        let undo = undoManager()
        records.selection = [a]
        _ = try vault.records.setNotes("Typed", for: a)
        records.askToFindDuplicates()
        records.askToMerge(try #require(list))
        let entry = try #require(merging)
        entry.kept = a
        #expect(records.save(entry))
        records.sheet = nil
        records.selection = []
        undo.undo()
        #expect(try vault.records.record(id: b)?.archivedAt == nil && vault.records.record(id: a)?.notes == "Typed")
        undo.undo()
        #expect(try vault.records.record(id: a)?.notes == "" && !undo.canUndo)
    }

    @Test func theListKeepsItsPlaceWhileDrewMerges() async throws {
        let x = try vault.records.create(.person, name: "Ann Poe").id, y = try vault.records.create(.person, name: "Ann Poe").id
        records.askToFindDuplicates()
        let list = try #require(list)
        list.selection = list.groups.first { !$0.ids.contains(x) }?.id
        records.askToMerge(list)
        try await Task.sleep(for: .milliseconds(700))
        #expect(list.groups.count == 2)
        let entry = try #require(merging)
        records.leave(entry)
        #expect(list.selected.map { Set($0.ids) } == [a, b] && [x, y].count == 2)
        // Locking lets go of both.
        records.askToMerge(list)
        records.close()
        #expect(list.groups.isEmpty)
    }

    @Test(arguments: [true, false]) func theListIsEmptiedOnceItsClosed(_ isMerging: Bool) async throws {
        records.askToFindDuplicates()
        let list = try #require(list)
        if isMerging { records.askToMerge(list) }
        records.sheet = nil
        #expect(try await eventually { list.groups.isEmpty })
    }

    @Test func notTheSameTakesThemOffAndUndoPutsThemBack() throws {
        let undo = undoManager()
        records.askToFindDuplicates()
        let list = try #require(list)
        records.keepApart(list)
        #expect(list.groups.isEmpty && list.selection == nil)
        #expect(undo.undoActionName == "Not the Same")
        undo.undo()
        list.reload()
        #expect(list.groups.map { Set($0.ids) } == [[a, b]])
    }

    @Test func returnMergesAndComesBackToTheList() async throws {
        let undo = undoManager()
        let window = try await window()
        let list = try #require(list)
        try window.press(.enter)
        #expect(try await eventually { merging != nil && window.shows("Merge 2 People") })
        #expect(merging.map { Set($0.merge.ids) } == [a, b])
        try window.press(.enter)
        #expect(try await eventually { records.sheet == .duplicates(list) && window.shows("Find Duplicates") })
        #expect(list.groups.isEmpty)
        #expect(try vault.records.rows(RecordQuery(kind: .person)).count == 2)
        #expect(undo.undoActionName == "Merge")
        try window.press(.escape)
        #expect(try await eventually { records.sheet == nil })
        window.close()
    }

    @Test func cancellingAMergeComesBackToTheList() async throws {
        let window = try await window()
        let list = try #require(list)
        records.askToMerge(list)
        #expect(try await eventually { window.shows("Merge 2 People") })
        try window.press(.escape)
        #expect(try await eventually { records.sheet == .duplicates(list) && window.shows("Find Duplicates") })
        // The list was closed while the Merge sheet showed, and closed sheets forget what they held half a second later.
        try await Task.sleep(for: .milliseconds(700))
        #expect(list.groups.count == 1)
        #expect(try vault.records.rows(RecordQuery(kind: .person)).count == 3)
        window.close()
    }

    @Test func aGroupThatChangedSaysWhy() throws {
        records.askToFindDuplicates()
        let list = try #require(list)
        try vault.records.archive([b])
        records.askToMerge(list)
        #expect(records.sheet == .duplicates(list) && records.problem == nil)
        #expect(list.complaint == "One of them is in the Archive now. Restore it to merge it.")
        #expect(list.groups.isEmpty)
    }

    @Test func lockingClosesItAndForgetsTheNames() throws {
        records.askToFindDuplicates()
        let list = try #require(list)
        records.close()
        #expect(records.sheet == nil && list.groups.isEmpty)
    }
}
