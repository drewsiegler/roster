import Foundation
import RosterKit
import Testing
@testable import Roster

@MainActor
struct FilterAndBulkTests {
    private let vault: TestVault
    private let model: RecordsModel
    private let undo = UndoManager()
    /// A, B, C and D.
    private let people: [Record]

    init() async throws {
        vault = try TestVault()
        let records = vault.records
        people = try ["A", "B", "C", "D"].map { try records.create(.person, name: "\($0) Sample") }
        model = RecordsModel(database: vault.database)
        undo.groupsByEvent = false
        model.undoManager = undo
        let model = model
        #expect(try await eventually { model.rows.count == 4 })
    }

    private func id(_ index: Int) -> String { people[index].id }
    private var shown: [String] { model.rows.map { String($0.name.prefix(1)) } }
    private var selected: [String] { model.rows.filter { model.selection.contains($0.id) }.map { String($0.name.prefix(1)) } }

    private func waitForRows(_ expected: String...) async throws -> Bool {
        try await eventually { shown == expected && model.rowsSection == model.section }
    }

    // MARK: Filters

    @Test func typingWaitsAMomentBeforeSearching() async throws {
        model.searchText = "b"
        model.searchText = "b sam"
        #expect(model.query.searchText == "")
        #expect(try await waitForRows("B"))
        #expect(model.query.searchText == "b sam")
    }

    @Test func clearingFiltersKeepsTheSection() async throws {
        let org = try vault.records.create(.org, name: "Org")
        model.section = .kind(.org)
        model.sort = RecordSort(field: .email)
        #expect(!model.hasFilters)
        model.searchText = "nothing"
        model.query.engagement = .atLeast(2)
        model.query.scope = .includingArchived
        #expect(model.hasFilters)
        #expect(try await eventually { model.rowsSection == .kind(.org) && model.rows.isEmpty && model.query.searchText == "nothing" })
        #expect(model.hidesMatches)
        model.clearFilters()
        #expect(model.section == .kind(.org))
        #expect(model.sort == RecordSort(field: .email))
        #expect(model.searchText == "" && !model.hasFilters && !model.hidesMatches)
        #expect(try await eventually { model.rows.map(\.id) == [org.id] })
    }

    /// Text that was typed just before must not come back.
    @Test func goingSomewhereElseStartsWithNoFilters() async throws {
        model.searchText = "b"
        model.section = .kind(.org)
        #expect(model.searchText == "" && !model.hasFilters)
        try await Task.sleep(for: .milliseconds(250))
        #expect(model.query.searchText == "")
        // A new record would be hidden by the filter, too.
        model.section = .kind(.person)
        model.searchText = "b"
        model.newRecord()
        #expect(model.searchText == "")
        #expect(try await eventually { model.rows.count == 5 })
    }

    @Test func includingArchivedIsNotCountedAsHidingAnything() {
        model.query.scope = .includingArchived
        #expect(model.hasFilters)
        #expect(!model.hidesMatches)
    }

    @Test func deletingTheTagInTheFilterClearsIt() async throws {
        model.addTags("Housing", to: [id(0)])
        #expect(try await eventually { model.tags.count == 1 })
        model.query.tagID = model.tags[0].id
        #expect(try await waitForRows("A"))
        model.deleteTag(model.tags[0].id)
        #expect(try await waitForRows("A", "B", "C", "D"))
        #expect(!model.hasFilters)
    }

    // MARK: What an action applies to

    @Test func bulkActionsTouchOnlySelectedRowsThatAreShowing() async throws {
        model.selection = Set(people.map(\.id))
        model.addTags("Housing", to: [id(0), id(1), id(2)])
        #expect(try await eventually { model.tags.count == 1 })
        model.query.tagID = model.tags[0].id
        #expect(try await waitForRows("A", "B", "C"))
        #expect(model.selection == [id(0), id(1), id(2)])
        // A row that an edit takes out of the list isn't touched either.
        try vault.records.archive([id(1)])
        #expect(try await waitForRows("A", "C"))
        #expect(model.targets.map(\.id) == [id(0), id(2)])
        model.setEngagement(3, for: model.targets.map(\.id))
        #expect(try people.map { try vault.records.record(id: $0.id)?.engagementRank } == [3, nil, 3, nil])
    }

    @Test func theRecordThatIsOpenCounts() async throws {
        model.selection = [id(0)]
        model.searchText = "sample"
        #expect(try await eventually { model.query.searchText == "sample" && model.rows.count == 4 })
        model.edit(.name, to: "Other", for: [id(0)])
        #expect(try await waitForRows("B", "C", "D"))
        #expect(model.targets.map(\.id) == [id(0)])
    }

    @Test func engagementNeedsOneLadder() async throws {
        let org = try vault.records.create(.org, name: "Org")
        let issue = try vault.records.create(.issue, name: "Issue")
        #expect(model.ladder == nil)
        model.selection = [id(0), id(1)]
        #expect(model.ladder == .person)
        model.addTags("Mixed", to: [id(0), org.id, issue.id])
        #expect(try await eventually { model.tags.count == 1 })
        model.section = .tag(model.tags[0].id)
        #expect(try await eventually { model.rowsSection == model.section && model.rows.count == 3 })
        model.selection = [id(0), org.id]
        #expect(model.ladder == nil)
        model.selection = [org.id]
        #expect(model.ladder == .org)
        model.selection = [issue.id]
        #expect(model.ladder == nil)
    }

    // MARK: The Archive

    @Test func archivingMovesTheSelectionToTheNextRow() async throws {
        model.selection = [id(1)]
        model.archiveTargets()
        #expect(model.selection == [id(2)])
        #expect(try await waitForRows("A", "C", "D"))
        #expect(selected == ["C"])
        model.selection = [id(2), id(3)]
        model.archiveTargets()
        #expect(model.selection == [id(0)])
        #expect(try await waitForRows("A"))
        model.archiveTargets()
        #expect(model.selection == [])
        #expect(try await waitForRows())
    }

    @Test func archivedRowsThatStayInSightStaySelected() async throws {
        model.query.scope = .includingArchived
        model.selection = [id(1)]
        model.archiveTargets()
        #expect(model.selection == [id(1)])
        #expect(try await eventually { model.rows.first { $0.id == id(1) }?.archivedAt != nil })
        #expect(!model.canArchive && model.canRestore)
        model.restoreTargets()
        #expect(model.canArchive && !model.canRestore)
    }

    @Test func undoingAnArchiveSelectsWhatCameBack() async throws {
        model.selection = [id(1)]
        model.draftNotes("Typed before")
        model.archiveTargets()
        #expect(try await waitForRows("A", "C", "D"))
        #expect(undo.undoMenuItemTitle == "Undo Archive")
        undo.undo()
        #expect(try await waitForRows("A", "B", "C", "D"))
        #expect(model.selection == [id(1)])
        #expect(model.detail?.notes == "Typed before")
    }

    @Test func restoringMovesOnInTheArchive() async throws {
        try vault.records.archive([id(0), id(1)])
        model.section = .archive
        #expect(try await waitForRows("A", "B"))
        model.selection = [id(0)]
        #expect(model.canRestore && !model.canArchive && model.canDeleteForever)
        model.restoreTargets()
        #expect(model.selection == [id(1)])
        #expect(try await waitForRows("B"))
        #expect(try vault.records.record(id: id(0))?.archivedAt == nil)
    }

    @Test func deletingForeverCannotBeUndone() async throws {
        model.setEngagement(2, for: [id(0)])
        try vault.records.archive([id(0), id(1)])
        model.section = .archive
        #expect(try await waitForRows("A", "B"))
        model.selection = [id(0)]
        model.draftNotes("Typed before")
        model.askToDeleteForever()
        #expect(model.sheet == .deleteForever(ids: [id(0)], name: "A Sample", DeletionSummary(records: 1)))
        #expect(try vault.records.record(id: id(0)) != nil)
        #expect(undo.canUndo)
        model.deleteForever([id(0)])
        #expect(try vault.records.record(id: id(0)) == nil)
        #expect(!undo.canUndo && !undo.canRedo)
        #expect(model.selection == [id(1)])
        #expect(try await waitForRows("B"))
        #expect(!undo.canUndo)
    }

    @Test func onlyTheArchiveDeletesForever() async throws {
        try vault.records.archive([id(0)])
        model.query.scope = .includingArchived
        model.selection = [id(0)]
        #expect(!model.canDeleteForever)
        model.askToDeleteForever()
        #expect(model.sheet == nil)
        #expect(model.problem == nil)
    }
}
