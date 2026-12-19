import AppKit
import RosterKit
import Testing
@testable import Roster

@MainActor
struct RecordTableTests {
    private let vault: TestVault
    private let controller = RecordTableController()
    private let window: NSWindow

    init() throws {
        vault = try TestVault()
        window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.scrollView
    }

    private func show(_ section: RecordsModel.Section = .kind(.person), selection: Set<String> = []) throws {
        let query = switch section {
        case .kind(let kind): RecordQuery(kind: kind)
        case .archive: RecordQuery(scope: .archivedOnly)
        case .tag(let id): RecordQuery(tagID: id)
        }
        controller.update(rows: try vault.records.rows(query), section: section, selection: selection, levels: [:])
        controller.table.layoutSubtreeIfNeeded()
    }

    private func text(row: Int, column: String) -> String? {
        let column = controller.table.column(withIdentifier: .init(column))
        guard column >= 0 else { return nil }
        return (controller.table.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue
    }

    @Test func showsTheRecords() throws {
        for name in ["Beta", "Alpha"] { _ = try vault.records.create(.person, name: name) }
        try show()
        #expect(controller.table.numberOfRows == 2)
        #expect(text(row: 0, column: "name") == "Alpha")
        #expect(text(row: 1, column: "name") == "Beta")
    }

    @Test func eachListHasItsOwnColumns() throws {
        try show()
        #expect(controller.table.tableColumns.map(\.title) == ["Name", "Pronouns", "Engagement", "Tags", "Email", "Phone"])
        try show(.kind(.campaign))
        #expect(controller.table.tableColumns.map(\.title) == ["Name", "Status", "Starts", "Ends", "Tags"])
        try show(.archive)
        #expect(controller.table.tableColumns.map(\.title) == ["Name", "Kind", "Category", "Tags", "Changed", "Archived"])
        try show(.tag("t1"))
        #expect(controller.table.tableColumns.map(\.title) == ["Name", "Kind", "Category", "Tags", "Changed"])
    }

    /// The same people stay selected when an edit moves them to other rows.
    @Test func theSelectionFollowsTheRecords() throws {
        let ids = try ["Alpha", "Beta", "Gamma"].map { try vault.records.create(.person, name: $0).id }
        var reported: [Set<String>] = []
        controller.onSelect = { reported.append($0) }
        try show(selection: [ids[0]])
        #expect(controller.table.selectedRowIndexes == [0])
        try vault.records.setText("Zeta", of: .name, for: [ids[0]])
        try show(selection: [ids[0]])
        #expect(controller.table.selectedRowIndexes == [2])
        #expect(reported.isEmpty)

        controller.table.selectRowIndexes([0, 1], byExtendingSelection: false)
        #expect(reported == [[ids[1], ids[2]]])
    }

    @Test func aRecordSelectedElsewhereScrollsIntoView() throws {
        let ids = try (0..<60).map { try vault.records.create(.person, name: "Sample \($0)").id }
        try show()
        #expect(!controller.table.rows(in: controller.table.visibleRect).contains(59))
        try show(selection: [ids[59]])
        #expect(controller.table.rows(in: controller.table.visibleRect).contains(59))
    }

    /// Redrawing everything would close an open editor and lose the scroll position.
    @Test func anEditOnlyRedrawsItsOwnRow() throws {
        let ids = try ["Alpha", "Beta", "Gamma"].map { try vault.records.create(.person, name: $0).id }
        try show()
        let before = controller.reloadedRows
        try vault.records.setText("555-0100", of: .phone, for: [ids[1]])
        try show()
        #expect(controller.reloadedRows == before + 1)
        #expect(text(row: 1, column: "phone") == "555-0100")
        try show()
        #expect(controller.reloadedRows == before + 1)
    }

    /// Otherwise macOS would write the columns to a plain settings file.
    @Test func macOSDoesNotSaveTheColumns() throws {
        try show()
        #expect(!controller.table.autosaveTableColumns)
        #expect(controller.table.autosaveName == nil)
    }
}
