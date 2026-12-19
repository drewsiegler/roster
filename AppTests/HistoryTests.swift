import Foundation
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Following links, and going back.
@MainActor
struct HistoryTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let people: [String]
    private let org: String

    init() async throws {
        vault = try TestVault()
        people = try ["Sample One", "Sample Two", "Other Three"].map { [vault] in try vault.records.create(.person, name: $0).id }
        org = try vault.records.create(.org, name: "Sample Org").id
        try vault.link(people, .memberOf, org)
        records = RecordsModel(database: vault.database)
        try #require(await settled())
    }

    private func settled() async throws -> Bool {
        try await eventually { records.rowsSection == records.section && records.rowsQuery == records.query }
    }

    @Test func followingALinkOpensItsList() async throws {
        records.selection = [people[0]]
        records.open(org)
        #expect(records.section == .kind(.org) && records.detail?.id == org)
        #expect(try await settled())
        #expect(records.selection == [org])
    }

    @Test func aRecordThatIsShowingOpensWhereItIs() async throws {
        records.searchText = "sample"
        #expect(try await eventually { records.rows.count == 2 })
        records.selection = [people[0]]
        records.open(people[1])
        #expect(records.selection == [people[1]] && records.searchText == "sample")
        // This one isn't in the search, so the search has to go.
        records.open(people[2])
        #expect(records.searchText == "" && !records.hasFilters)
        #expect(try await eventually { records.rows.count == 3 })
        #expect(records.detail?.id == people[2])
    }

    @Test func anArchivedRecordOpensInTheArchive() async throws {
        try vault.records.archive([org])
        records.selection = [people[0]]
        records.open(org)
        #expect(records.section == .archive && records.detail?.id == org)
        #expect(try await settled())
        #expect(records.selection == [org])
    }

    @Test func backReturnsToTheSameSearchAndSelection() async throws {
        records.searchText = "sample"
        #expect(try await eventually { records.rows.count == 2 })
        records.query.scope = .includingArchived
        records.sort = RecordSort(field: .email, ascending: false)
        records.selection = Set(people[0...1])
        let query = records.query
        records.open(org)
        #expect(try await settled())

        records.goBack()
        #expect(records.section == .kind(.person) && records.query == query && records.searchText == "sample")
        #expect(try await settled())
        #expect(records.selection == Set(people[0...1]))
        #expect(records.history.back.isEmpty)

        records.goForward()
        #expect(try await settled())
        #expect(records.section == .kind(.org) && records.selection == [org])
        #expect(records.history.forward.isEmpty && records.history.back.count == 1)
    }

    @Test func aNewJumpClearsForward() async throws {
        records.selection = [people[0]]
        records.open(org)
        records.open(people[1])
        records.goBack()
        #expect(records.detail?.id == org)
        records.open(people[2])
        #expect(records.history.forward.isEmpty)
        records.goBack()
        records.goBack()
        #expect(records.detail?.id == people[0])
        // There's nowhere left to go.
        records.goBack()
        #expect(records.detail?.id == people[0])
    }

    @Test func placesThatAreGoneAreSkipped() async throws {
        try vault.tags.add(["Sample Tag"], to: [people[0]])
        #expect(try await eventually { records.tags.count == 1 })
        let tag = try #require(records.tags.first).id
        records.selection = [people[2]]
        records.open(org)
        records.section = .tag(tag)
        #expect(try await settled())
        records.selection = [people[0]]
        records.open(people[1])
        records.open(org)
        #expect(records.history.back.count == 3)

        try vault.tags.delete(tag)
        try vault.records.archive([people[1]])
        try vault.records.deleteForever([people[1]])
        #expect(try await eventually { records.tags.isEmpty })
        records.goBack()
        #expect(records.detail?.id == people[2])
        #expect(records.history.back.isEmpty)
    }

    @Test func openingTheOpenRecordIsNotAJump() {
        records.selection = [people[0]]
        records.open(people[0])
        records.open("gone")
        #expect(records.history.back.isEmpty && records.selection == [people[0]] && records.problem == nil)
    }

    @Test func itRemembersFiftyPlaces() {
        for index in 0..<60 { records.open(index.isMultiple(of: 2) ? people[0] : people[1]) }
        #expect(records.history.back.count == 50)
    }

    @Test func whatWasTypedIsSavedBeforeLeaving() throws {
        records.selection = [people[0]]
        records.draftNotes("Half a sent")
        records.type("555-0100", in: .phone)
        records.open(org)
        let saved = try #require(try vault.records.record(id: people[0]))
        #expect(saved.notes == "Half a sent" && saved.phone == "555-0100")
    }

    /// The selection is set before the new list arrives.
    @Test func theOpenedRecordIsInSight() async throws {
        let orgs = try (1...300).map { try vault.records.create(.org, name: "Sample Org \($0)").id }
        let window = TestWindow(RecordTable(records: records).frame(width: 600, height: 300))
        records.selection = [people[0]]
        #expect(try await settled())
        let table = try #require(window.views(NSTableView.self).first)
        records.open(orgs[249])
        #expect(try await eventually { table.numberOfRows == 301 && table.selectedRow > 0 })
        #expect(table.rows(in: table.visibleRect).contains(table.selectedRow))
        window.close()
    }
}
