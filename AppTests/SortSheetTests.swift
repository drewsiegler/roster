import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// View → Sort…, which does what clicking a heading does.
@MainActor
struct SortSheetTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        for (name, email) in [("Ada", "c@example.org"), ("Ben", "a@example.org"), ("Cy", "b@example.org")] {
            _ = try vault.records.setText(email, of: .email, for: [try vault.records.create(.person, name: name).id])
        }
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordListView(records: records).frame(width: 1000, height: 400)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private var names: [String] { records.rows.map(\.name) }

    private func makeColumn(_ name: String) throws -> CustomField {
        let draft = ColumnDraft(kind: .person)
        draft.name = name
        #expect(records.save(draft))
        return try #require(records.fields(of: .person).first { $0.name == name })
    }

    private func table(in window: TestWindow) throws -> RecordTableView {
        func find(_ view: NSView?) -> RecordTableView? { view as? RecordTableView ?? view?.subviews.lazy.compactMap(find).first }
        return try #require(find(window.window.contentView))
    }

    @Test func sortingFromTheMenuMatchesTheHeading() async throws {
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { names == ["Ada", "Ben", "Cy"] })
        let table = try table(in: window)
        records.askToSort()
        #expect(try await eventually { window.shows("Sort the List") })
        try await Task.sleep(for: .milliseconds(80))
        // E goes through Email and Engagement, whichever is first.
        for _ in 0..<2 where window.value("Column") != "Email" {
            let before = window.value("Column")
            try window.press(letter: "e")
            #expect(try await eventually { window.value("Column") != before })
        }
        #expect(window.value("Column") == "Email", "\(String(describing: window.value("Column")))")
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.down)
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil && names == ["Ada", "Cy", "Ben"] })
        #expect(records.sort == RecordSort(field: .email, ascending: false))
        // The heading has the arrow, and clicking it goes on from there.
        #expect(try await eventually { table.sortDescriptors.first?.key == "email" && table.sortDescriptors.first?.ascending == false })
        table.sortDescriptors = [NSSortDescriptor(key: "email", ascending: true)]
        #expect(try await eventually { names == ["Ben", "Cy", "Ada"] })
        window.close()
    }

    @Test func onlyColumnsThatShowAreOffered() async throws {
        _ = try makeColumn("Ward")
        let hidden = try makeColumn("Precinct")
        records.setShown(false, hidden)
        let offered = records.sortColumns.map(\.name)
        #expect(offered.first == "Name" && offered.contains("Ward") && !offered.contains("Precinct") && !offered.contains(""))
        records.sort(by: .custom(hidden.id), ascending: true)
        #expect(records.sort == RecordSort())
    }

    /// Settings can delete a column while this is open.
    @Test func aColumnDeletedWhileSortingIsOpenIsLeftOut() async throws {
        let ward = try makeColumn("Ward")
        records.sort(by: .custom(ward.id), ascending: false)
        #expect(records.sort == RecordSort(column: .custom(ward.id), ascending: false))
        let window = TestWindow(Host(records: records))
        records.askToSort()
        #expect(try await eventually { window.value("Column") == "Ward" })
        records.deleteColumn(ward.id)
        #expect(try await eventually { window.value("Column") == "Name" }, "\(String(describing: window.value("Column")))")
        #expect(!records.sortColumns.contains { $0.value == .custom(ward.id) })
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.sort.column == .field(.name))
        window.close()
    }

    @Test func theSpectrumHasNothingToSort() async throws {
        let issue = try vault.records.create(.issue, name: "Rent").id
        #expect(records.canSort)
        records.section = .spectrum(issue)
        #expect(!records.canSort)
        records.askToSort()
        #expect(records.sheet == nil)
    }
}
