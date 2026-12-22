import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// ⌘K: finding any record by name.
@MainActor
struct JumpTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let person: String
    private let org: String

    init() throws {
        vault = try TestVault()
        person = try vault.records.create(.person, name: "Sample Person").id
        org = try vault.records.create(.org, name: "Tenants United").id
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func jump(selecting ids: [String] = []) async throws -> TestWindow {
        #expect(try await eventually { records.rowsSection == records.section && Set(ids).isSubset(of: records.rows.map(\.id)) })
        records.selection = Set(ids)
        let window = TestWindow(Host(records: records))
        records.askToJump()
        #expect(try await eventually { window.focus == "Name or email" })
        return window
    }

    @Test func returnOpensARecordOfAnyKind() async throws {
        let window = try await jump(selecting: [person])
        try window.type("ten")
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.section == .kind(.org) && records.detail?.id == org)
        records.goBack()
        #expect(records.detail?.id == person)
        window.close()
    }

    @Test func archivedAndFilteredRecordsAreFoundToo() async throws {
        try vault.records.archive([org])
        records.query.engagement = .atLeast(3)
        let window = try await jump()
        try window.type("ten")
        #expect(try await eventually { window.shows("Archived") })
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.section == .archive && records.detail?.id == org)

        records.askToJump()
        #expect(try await eventually { window.focus == "Name or email" })
        try window.type("samp")
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.section == .kind(.person) && records.detail?.id == person && !records.hasFilters)
        window.close()
    }

    @Test func itNeverOffersToCreateARecord() async throws {
        let window = try await jump()
        try window.type("Brand New")
        #expect(try await eventually { window.shows("No matches") })
        #expect(!window.shows("Create"))
        try window.press(.enter)
        try window.press(.optionReturn)
        #expect(window.focus == "Name or email")
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.history.back.isEmpty)
        window.close()
    }

    // MARK: Option-Return

    @Test func optionReturnLinksTheSelectedRecord() async throws {
        let window = try await jump(selecting: [person])
        #expect(window.shows("Option-Return links it to the selected record."))
        try window.type("ten")
        try window.press(.optionReturn)
        // It goes straight to how they're linked.
        #expect(try await eventually { window.focus == "Role" })
        #expect(window.shows("Link “Sample Person” to “Tenants United”"))
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.links.map(\.other.name) == ["Tenants United"])
        #expect(records.detail?.id == person && records.history.back.isEmpty)
        window.close()
    }

    @Test func optionReturnLinksEverySelectedRecord() async throws {
        let people = try [person] + (2...12).map { try vault.records.create(.person, name: "Sample Person \($0)").id }
        let window = try await jump(selecting: people)
        #expect(window.shows("Option-Return links it to the 12 selected records."))
        try window.type("ten")
        try window.press(.optionReturn)
        #expect(try await eventually { window.focus == "Role" })
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try vault.links.links(of: org).count == 12)
        window.close()
    }

    @Test func optionReturnDoesNothingWithoutASelection() async throws {
        let window = try await jump()
        #expect(!window.shows("Option-Return"))
        try window.type("ten")
        try window.press(.optionReturn)
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.focus == "Name or email")
        window.close()
    }

    @Test func aRecordIsNotLinkedToItself() async throws {
        let window = try await jump(selecting: [person])
        try window.type("sample")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.optionReturn)
        #expect(try await eventually { window.shows("A record can’t be linked to itself. Choose another one.") })
        #expect(window.focus == "Name or email")
        try window.type(" p")
        #expect(try await eventually { !window.shows("itself") })
        window.close()
    }

    /// The other record could be in the Archive, which the Link sheet doesn't search.
    @Test func choosingAnotherAfterwardsWorks() async throws {
        let window = try await jump(selecting: [person])
        try window.type("ten")
        try window.press(.optionReturn)
        #expect(try await eventually { window.focus == "Role" })
        try window.click("Choose Another…")
        #expect(try await eventually { window.focus == "Name or email" })
        try window.type("tenants")
        #expect(try await eventually { window.shows("Tenants United") })
        window.close()
    }

    // MARK: Closing

    @Test(arguments: [true, false]) func closingForgetsTheNames(isLocking: Bool) async throws {
        let window = try await jump(selecting: [person])
        guard case .jump(let search) = records.sheet else { return #expect(Bool(false)) }
        try window.type("ten")
        #expect(search.matches.count == 1)
        if isLocking { records.close() } else { try window.press(.escape) }
        #expect(try await eventually { window.window.attachedSheet == nil && search.matches.isEmpty })
        search.text = "tenants"
        #expect(search.matches.isEmpty)
        window.close()
    }

    @Test func emptyListsTeachTheShortcut() async throws {
        let window = TestWindow(EmptyListView(section: .kind(.place)).frame(width: 500, height: 300))
        #expect(try await eventually { window.shows("Press ⌘N to add one, or ⌘K to find any record.") })
        window.close()
    }
}
