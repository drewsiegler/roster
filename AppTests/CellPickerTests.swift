import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Double-clicking a cell that isn't text.
@MainActor
struct CellPickerTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let controller = RecordTableController()
    private let window: NSWindow

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
        controller.records = records
        window = NSWindow(contentRect: .init(x: 0, y: 0, width: 900, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.scrollView
    }

    private func show(_ record: Record) async throws {
        records.section = .kind(record.kind)
        let section = RecordsModel.Section.kind(record.kind)
        #expect(try await eventually { records.rowsSection == section && records.rows.count == 1 })
        controller.update(.init(rows: records.rows, section: section, columns: records.layout.columns, selection: [], levels: records.levels))
        controller.table.layoutSubtreeIfNeeded()
    }

    private func open(_ field: RecordField) {
        controller.open(row: 0, column: controller.table.column(withIdentifier: .init(field.rawValue)))
    }

    private func current(_ record: Record) throws -> Record {
        try #require(try vault.records.record(id: record.id))
    }

    private func choose(_ title: String, in menu: NSMenu) throws {
        menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
    }

    @Test func engagementOpensBothLaddersForAnOrg() async throws {
        let org = try vault.records.create(.org, name: "Sample Org")
        try vault.records.setEngagement(2, for: [org.id])
        try await show(org)
        var opened: NSMenu?
        controller.openMenu = { menu, _, _ in opened = menu }
        open(.engagement)
        let menu = try #require(opened)
        let levels = try vault.records.engagementLevels(for: .org)
        let friendly = levels.filter { !$0.isAdversarial }.map(\.name)
        // Mildest first, like the menu in the detail column.
        let adversarial = levels.filter(\.isAdversarial).reversed().map(\.name)
        #expect(menu.items.map(\.title) == ["None"] + friendly + ["Adversarial"] + adversarial)
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == [friendly[1]])

        try choose(adversarial[0], in: menu)
        #expect(try current(org).engagementRank == -1)
        try choose("None", in: menu)
        #expect(try current(org).engagementRank == nil)
    }

    @Test func peopleHaveOneLadder() async throws {
        let person = try vault.records.create(.person, name: "Sample")
        try await show(person)
        var opened: NSMenu?
        controller.openMenu = { menu, _, _ in opened = menu }
        open(.engagement)
        let menu = try #require(opened)
        #expect(menu.items.count == 6)
        #expect(menu.items.first { $0.state == .on }?.title == "None")
        #expect(controller.table.selectedRowIndexes == [0])
    }

    @Test func statusOpensItsMenu() async throws {
        let campaign = try vault.records.create(.campaign, name: "Sample")
        try await show(campaign)
        var opened: NSMenu?
        controller.openMenu = { menu, _, _ in opened = menu }
        open(.status)
        let menu = try #require(opened)
        #expect(menu.items.map(\.title) == ["None", "Active", "Paused", "Won", "Lost"])
        try choose("Paused", in: menu)
        #expect(try current(campaign).status == "paused")
        try choose("None", in: menu)
        #expect(try current(campaign).status == nil)
    }

    @Test func datesOpenAPicker() async throws {
        let event = try vault.records.create(.event, name: "Sample")
        try await show(event)
        window.orderFront(nil)
        open(.startsAt)
        let popover = try #require(controller.popover)
        #expect(popover.isShown)
        // Opening it doesn't set anything.
        #expect(try current(event).startsAt == nil)
        // Locking, or going to another list, closes it.
        controller.close()
        #expect(!popover.isShown)
        #expect(controller.popover == nil)
        window.close()
    }

    @Test func otherCellsDoNothing() async throws {
        let org = try vault.records.create(.org, name: "Sample Org")
        try vault.records.archive([org.id])
        records.section = .archive
        #expect(try await eventually { records.rowsSection == .archive && records.rows.count == 1 })
        controller.update(.init(rows: records.rows, section: .archive, columns: records.layout.columns, selection: [], levels: records.levels))
        var opened: NSMenu?
        controller.openMenu = { menu, _, _ in opened = menu }
        for field in [RecordField.kind, .updatedAt, .archivedAt] { open(field) }
        controller.open(row: -1, column: 0)
        controller.open(row: 0, column: -1)
        #expect(opened == nil && controller.popover == nil && controller.editing == nil)
    }
}
