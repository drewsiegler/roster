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
        default: RecordQuery()
        }
        controller.update(.init(rows: try vault.records.rows(query), section: section, columns: section.layout(saved: nil).columns, selection: selection))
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
        #expect(controller.table.tableColumns.filter { !$0.isHidden }.map(\.title) == ["Name", "Pronouns", "Engagement", "Last Contact", "Follow-up", "Tags", "Email", "Phone"])
        try show(.kind(.campaign))
        #expect(controller.table.tableColumns.filter { !$0.isHidden }.map(\.title) == ["Name", "Status", "Starts", "Ends", "Tags", "Follow-up"])
        try show(.archive)
        #expect(controller.table.tableColumns.filter { !$0.isHidden }.map(\.title) == ["Name", "Kind", "Category", "Tags", "Changed", "Archived"])
        try show(.tag("t1"))
        #expect(controller.table.tableColumns.filter { !$0.isHidden }.map(\.title) == ["Name", "Kind", "Category", "Tags", "Changed"])
    }

    /// The same people stay selected when an edit moves them to other rows.
    @Test func theSelectionFollowsTheRecords() async throws {
        let ids = try ["Alpha", "Beta", "Gamma"].map { try vault.records.create(.person, name: $0).id }
        let records = RecordsModel(database: vault.database)
        #expect(try await eventually { records.rows.count == 3 })
        controller.records = records
        try show(selection: [ids[0]])
        #expect(controller.table.selectedRowIndexes == [0])
        try vault.records.setText("Zeta", of: .name, for: [ids[0]])
        try show(selection: [ids[0]])
        #expect(controller.table.selectedRowIndexes == [2])
        #expect(records.selection.isEmpty)

        controller.table.selectRowIndexes([0, 1], byExtendingSelection: false)
        #expect(records.selection == [ids[1], ids[2]])
    }

    @Test func aRecordSelectedElsewhereScrollsIntoView() throws {
        let ids = try (0..<60).map { try vault.records.create(.person, name: "Sample \($0)").id }
        try show()
        #expect(!controller.table.rows(in: controller.table.visibleRect).contains(59))
        try show(selection: [ids[59]])
        #expect(controller.table.rows(in: controller.table.visibleRect).contains(59))
    }

    @Test func aNewListStartsAtTheTopLeft() throws {
        for number in 0..<60 { _ = try vault.records.create(.person, name: "Sample \(number)") }
        _ = try vault.records.create(.org, name: "Org")
        try show()
        controller.table.scrollRowToVisible(59)
        controller.table.scrollColumnToVisible(controller.table.column(withIdentifier: .init("phone")))
        #expect(controller.table.visibleRect.minX > 0)
        try show(.kind(.org))
        #expect(controller.table.visibleRect.minX == 0)
        #expect(controller.table.rows(in: controller.table.visibleRect).contains(0))
    }

    @Test func longTextEndsWithDots() throws {
        _ = try vault.records.create(.person, name: String(repeating: "Long ", count: 60))
        try show()
        let cell = controller.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSTableCellView
        #expect(cell?.textField?.lineBreakMode == .byTruncatingTail)
        #expect(cell?.textField?.cell?.isScrollable == false)
        #expect(cell?.textField?.usesSingleLineMode == true)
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

    /// 16 ms is one frame at 60 frames a second.
    @Test func scrollingTenThousandRowsIsSmooth() async throws {
        try SampleData.generate(count: 10_000, into: vault.database)
        let section = RecordsModel.Section.kind(.person)
        controller.update(.init(
            rows: try vault.records.rows(RecordQuery()), section: section, columns: section.layout(saved: nil).columns,
            levels: [.person: try vault.records.engagementLevels(for: .person)]))
        #expect(controller.table.numberOfRows == 10_000)
        window.setContentSize(NSSize(width: 1100, height: 700))
        window.orderFront(nil)
        window.displayIfNeeded()

        let clip = controller.scrollView.contentView
        var times: [Duration] = []
        for step in 1...200 {
            times.append(ContinuousClock().measure {
                clip.scroll(to: NSPoint(x: 0, y: step * 72))
                controller.scrollView.reflectScrolledClipView(clip)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
            })
            // Lets other tests run, so their work isn't counted here.
            await Task.yield()
        }
        let average = times.reduce(.zero, +) / times.count
        Attachment.record("average \(average), slowest \(times.max()!)", named: "scrolling.txt")
        #expect(average < .milliseconds(16), "average \(average), slowest \(times.max()!)")
        window.close()
    }

    /// Otherwise macOS would write the columns to a plain settings file.
    @Test func macOSDoesNotSaveTheColumns() throws {
        try show()
        #expect(!controller.table.autosaveTableColumns)
        #expect(controller.table.autosaveName == nil)
    }
}
