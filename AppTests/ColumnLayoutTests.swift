import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

@MainActor
struct ColumnLayoutTests {
    private let vault: TestVault
    private let people = RecordsModel.Section.kind(.person)

    init() throws {
        vault = try TestVault()
        _ = try vault.records.create(.person, name: "Sample")
    }

    private func shown(_ layout: TableLayout) -> [String] { layout.columns.filter(\.isVisible).map(\.id.rawValue) }

    // MARK: What was saved against what there is

    @Test func everyColumnIsThereAndOnlySomeShow() {
        let layout = people.layout(saved: nil)
        #expect(shown(layout) == ["name", "pronouns", "engagement", "lastContact", "followUpOn", "tags", "email", "phone"])
        #expect(Set(layout.columns.map(\.id.rawValue)) == Set(RecordField.fields(for: .person).map(\.rawValue)))
        #expect(layout.sort == RecordSort())
        #expect(RecordsModel.Section.archive.layout(saved: nil).columns.filter(\.isVisible).map(\.id.rawValue)
            == ["name", "kind", "category", "tags", "updatedAt", "archivedAt"])
    }

    @Test func aFieldAddedLaterAppearsHiddenAtTheEnd() {
        var old = people.layout(saved: nil)
        old.columns.removeAll { $0.id == .field(.phone) }
        old.columns.swapAt(1, 2)
        let layout = people.layout(saved: old)
        #expect(layout.columns.map(\.id) == old.columns.map(\.id) + [.field(.phone)])
        #expect(layout.columns.last?.isVisible == false)
    }

    @Test func unknownColumnsAreIgnored() {
        var saved = people.layout(saved: nil)
        saved.columns.insert(.init(id: .custom("gone"), width: 100, isVisible: true), at: 0)
        // Not a column for people, and one that's there twice.
        saved.columns.insert(.init(id: .field(.status), width: 100, isVisible: true), at: 0)
        saved.columns.append(saved.columns.first { $0.id == .field(.email) }!)
        saved.sort = RecordSort(field: .status)
        #expect(people.layout(saved: saved) == people.layout(saved: nil))
    }

    @Test func nameCannotBeHidden() async throws {
        var saved = people.layout(saved: nil)
        saved.columns = saved.columns.map { .init(id: $0.id, width: 1, isVisible: false) }
        let layout = people.layout(saved: saved)
        #expect(shown(layout) == ["name"])
        #expect(layout.columns.allSatisfy { $0.width >= 50 })

        let records = RecordsModel(database: vault.database)
        records.setColumn(.name, isVisible: false)
        #expect(shown(records.layout).contains("name"))
    }

    // MARK: Saving

    @Test func layoutSurvivesLockingAndReopening() async throws {
        let records = RecordsModel(database: vault.database)
        records.setColumn(.website, isVisible: true)
        records.setColumn(.pronouns, isVisible: false)
        var columns = records.layout.columns
        columns.append(columns.remove(at: 0))
        columns[0].width = 333
        records.arrange(columns)
        records.sort = RecordSort(field: .email, ascending: false)
        let people = records.layout
        records.section = .kind(.org)
        #expect(records.layout != people)
        records.sort = RecordSort(field: .category)
        // Straight to locking, without waiting for the delayed save.
        records.close()

        let reopened = RecordsModel(database: try vault.reopenedDatabase())
        #expect(reopened.layout == people)
        #expect(reopened.query.sort == RecordSort(field: .email, ascending: false))
        reopened.section = .kind(.org)
        #expect(reopened.sort == RecordSort(field: .category))
        reopened.close()
    }

    @Test func theLayoutSavesItselfAfterAPause() async throws {
        let records = RecordsModel(database: vault.database)
        records.setColumn(.website, isVisible: true)
        let layouts = LayoutRepository(vault.database)
        #expect(try await eventually { try layouts.layout(for: "person") == records.layout })
    }

    // MARK: The table

    private func openTable() async throws -> (RecordsModel, RecordTableController, NSWindow) {
        for name in ["Beta", "Alpha"] { try vault.records.setText("\(name)@example.org", of: .email, for: [vault.records.create(.person, name: name).id]) }
        let records = RecordsModel(database: vault.database)
        let window = NSWindow(contentViewController: NSHostingController(rootView: RecordTable(records: records).frame(width: 900, height: 300)))
        window.isReleasedWhenClosed = false
        func find(_ view: NSView?) -> RecordTableView? { view as? RecordTableView ?? view?.subviews.lazy.compactMap(find).first }
        #expect(try await eventually { find(window.contentView)?.numberOfRows == 3 })
        return (records, try #require(find(window.contentView)?.delegate as? RecordTableController), window)
    }

    private func titles(_ table: NSTableView) -> [String] { table.tableColumns.filter { !$0.isHidden }.map(\.title) }

    @Test func movingAndResizingAreRemembered() async throws {
        let (records, controller, window) = try await openTable()
        controller.table.moveColumn(0, toColumn: 2)
        controller.table.tableColumns[0].width = 222
        #expect(records.layout.columns.prefix(3).map(\.id.rawValue) == ["pronouns", "engagement", "name"])
        #expect(records.layout.columns[0].width == 222)
        records.section = .kind(.org)
        #expect(try await eventually { titles(controller.table).contains("Category") })
        records.section = people
        #expect(try await eventually { titles(controller.table).prefix(3) == ["Pronouns", "Engagement", "Name"] })
        #expect(controller.table.tableColumns[0].width == 222)
        window.close()
    }

    /// The table hears about a hidden column a moment later, and must not show it again in between.
    @Test func movingAColumnKeepsAnotherHidden() async throws {
        let (records, controller, window) = try await openTable()
        records.setColumn(.email, isVisible: false)
        controller.table.moveColumn(0, toColumn: 2)
        #expect(records.layout.columns.first { $0.id == .field(.email) }?.isVisible == false)
        #expect(try await eventually { titles(controller.table) == ["Pronouns", "Engagement", "Name", "Last Contact", "Follow-up", "Tags", "Phone"] })
        window.close()
    }

    @Test func theHeaderMenuShowsAndHidesColumns() async throws {
        let (records, controller, window) = try await openTable()
        let menu = try #require(controller.table.headerView?.menu)
        menu.delegate?.menuNeedsUpdate?(menu)
        #expect(menu.items.map(\.title) == records.layout.columns.map { $0.id.field!.title } + ["", "New Column…", "Edit Columns…"])
        #expect(menu.item(withTitle: "Name")?.isEnabled == false)
        #expect(menu.item(withTitle: "Email")?.state == .on && menu.item(withTitle: "Website")?.state == .off)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Website"))
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Email"))
        #expect(try await eventually { titles(controller.table).contains("Website") && !titles(controller.table).contains("Email") })
        window.close()
    }

    @Test func clickingAHeaderSortsAndThenReverses() async throws {
        let (records, controller, window) = try await openTable()
        let table = controller.table
        let email = try #require(table.tableColumns.first { $0.title == "Email" }?.sortDescriptorPrototype)
        #expect(table.sortDescriptors.first?.key == "name")
        table.sortDescriptors = [email]
        #expect(records.sort == RecordSort(field: .email))
        #expect(try await eventually { records.rows.map(\.name) == ["Alpha", "Beta", "Sample"] })
        table.sortDescriptors = [try #require(email.reversedSortDescriptor as? NSSortDescriptor)]
        #expect(records.sort == RecordSort(field: .email, ascending: false))
        #expect(try await eventually { records.rows.map(\.name) == ["Beta", "Alpha", "Sample"] })
        window.close()
    }

    @Test func sortingWhileEditingSavesTheCellFirst() async throws {
        let (records, controller, window) = try await openTable()
        window.makeFirstResponder(controller.table)
        controller.edit(.name, row: 0)
        (window.firstResponder as? NSTextView)?.insertText("Zeta", replacementRange: NSRange(location: NSNotFound, length: 0))
        controller.table.sortDescriptors = [NSSortDescriptor(key: "email", ascending: true)]
        #expect(controller.editing == nil)
        #expect(try await eventually { records.rows.map(\.name) == ["Zeta", "Beta", "Sample"] })
        window.close()
    }

    /// Column names will be private once Drew can add columns, and UserDefaults isn't encrypted.
    @Test func nothingAboutColumnsReachesUserDefaults() async throws {
        let (records, controller, window) = try await openTable()
        controller.table.moveColumn(0, toColumn: 2)
        records.setColumn(.website, isVisible: true)
        records.sort = RecordSort(field: .email)
        records.close()
        #expect(!controller.table.autosaveTableColumns)
        #expect(controller.table.autosaveName == nil)
        let domain = UserDefaults.standard.persistentDomain(forName: try #require(Bundle.main.bundleIdentifier)) ?? [:]
        #expect(domain.keys.filter { $0.contains("NSTableView") || $0.contains("Column") } == [])
        window.close()
    }
}
