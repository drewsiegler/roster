import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Drew's columns in the real table.
@MainActor
struct ColumnCellTests {
    private let vault: TestVault
    private var fields: [FieldType: CustomField] = [:]
    private let records: RecordsModel
    private let window: TestWindow

    init() async throws {
        vault = try TestVault()
        for name in ["Alpha", "Beta"] { _ = try vault.records.create(.person, name: name) }
        for type in FieldType.allCases {
            fields[type] = try vault.addColumn("My \(type)", type, choices: type.hasChoices ? ["North", "East", "South"] : [])
        }
        records = RecordsModel(database: vault.database)
        for field in [RecordField.pronouns, .engagement, .lastContact, .followUpOn, .tags, .email, .phone] { records.setColumn(field, isVisible: false) }
        for field in records.fields { records.setColumn(.custom(field.id), isVisible: true) }
        window = TestWindow(RecordTable(records: records).frame(width: 1400, height: 300))
        _ = try await table()
    }

    @discardableResult
    private func table() async throws -> RecordTableController {
        #expect(try await eventually { window.views(RecordTableView.self).first?.numberOfRows == 2 })
        return try #require(window.views(RecordTableView.self).first?.delegate as? RecordTableController)
    }

    private func column(_ field: CustomField, _ controller: RecordTableController) -> Int {
        controller.table.column(withIdentifier: .init(ColumnID.custom(field.id).rawValue))
    }

    /// What a cell shows, once the table has what the model has.
    private func shown(_ field: CustomField, row: Int = 0) async throws -> String? {
        let controller = try await table()
        #expect(try await eventually { controller.content.values == records.values })
        let cell = controller.table.view(atColumn: column(field, controller), row: row, makeIfNecessary: true)
        return (cell as? NSTableCellView)?.textField?.stringValue
    }

    private func open(_ field: CustomField, row: Int = 0) async throws -> RecordTableController {
        let controller = try await table()
        controller.open(row: row, column: column(field, controller))
        return controller
    }

    private func saved(_ field: CustomField, row: Int = 0) throws -> String? { try vault.fields.values(ofRecord: records.rows[row].id)[field.id] }

    private var popover: NSPopover? { get async throws { try await table().popover } }

    /// A window with what a popover shows, because a popover's own window isn't in front either.
    private func press(_ name: String, in popover: NSPopover?) throws {
        let view = try #require(popover?.contentViewController?.view)
        func find(_ view: NSObject, depth: Int = 0) -> NSObject? {
            guard depth < 40 else { return nil }
            if let label = view.value(forKey: "accessibilityLabel") as? String, label == name { return view }
            return (view.value(forKey: "accessibilityChildren") as? [NSObject] ?? []).lazy.compactMap { find($0, depth: depth + 1) }.first
        }
        let button = try #require(find(view), "There's no “\(name)”")
        _ = button.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    /// They're read after the rows, when the cells are already on screen.
    @Test func cellsFillInWhenTheirValuesArrive() async throws {
        let text = fields[.text]!
        let controller = try await table()
        records.setColumn(.custom(text.id), isVisible: false)
        records.setValue("late", of: text, for: [records.rows[0].id])
        #expect(try await eventually { controller.content.rows == records.rows && controller.content.values[text.id] == nil })
        records.setColumn(.custom(text.id), isVisible: true)
        #expect(try await eventually { controller.content.columns == records.layout.columns })
        func cell() -> String? {
            (controller.table.view(atColumn: column(text, controller), row: 0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue
        }
        _ = cell()
        #expect(try await eventually { records.values[text.id]?.isEmpty == false && controller.content.values == records.values })
        #expect(cell() == "late")
        window.close()
    }

    // MARK: Typing

    @Test func tabGoesFromCellToCell() async throws {
        let text = fields[.text]!, number = fields[.number]!, url = fields[.url]!
        let controller = try await open(text)
        try window.type("Al")
        try window.press(.tab)
        // Saved, and shown right away.
        #expect(try saved(text) == "Al")
        #expect(try await shown(text) == "Al")
        #expect(controller.editing?.column == .custom(number.id))
        try window.type("12.50")
        try window.press(.tab)
        #expect(try saved(number) == "12.5")
        #expect(try await shown(number) == 12.5.formatted())
        // Long text, dates, checkboxes and choices aren't typed in place.
        #expect(controller.editing?.column == .custom(url.id))
        try window.type("https://example.org")
        try window.press(.tab)
        #expect(controller.editing?.column == .field(.name))
        try window.press(.escape)
        #expect(try saved(url) == "https://example.org")
        #expect(try await eventually { controller.content.rows == records.rows && controller.content.values == records.values })
        #expect(try await shown(url) == "https://example.org")
        window.close()
    }

    @Test func numbersLineUpOnTheRight() async throws {
        let controller = try await table()
        let number = fields[.number]!
        let header = controller.table.tableColumns[column(number, controller)]
        #expect(header.title == "My number" && header.headerCell.alignment == .right)
        let cell = controller.table.view(atColumn: column(number, controller), row: 0, makeIfNecessary: true) as? NSTableCellView
        #expect(cell?.textField?.alignment == .right)
        window.close()
    }

    @Test func whatIsNotANumberGoesBack() async throws {
        let number = fields[.number]!
        records.setValue("3", of: number, for: [records.rows[0].id])
        #expect(try await eventually { records.values[number.id]?.count == 1 })
        _ = try await open(number)
        try window.type("three")
        try window.press(.enter)
        #expect(try saved(number) == "3")
        #expect(try await shown(number) == "3")
        #expect(records.problem?.contains("isn’t a number") == true)
        window.close()
    }

    @Test func escapeLeavesTheCellAsItWas() async throws {
        let text = fields[.text]!
        let controller = try await open(text)
        try window.type("Al")
        try window.press(.escape)
        #expect(controller.editing == nil)
        #expect(try saved(text) == nil)
        #expect(try await shown(text) == "")
        window.close()
    }

    @Test func lockingWhileTypingSaves() async throws {
        let text = fields[.text]!
        _ = try await open(text)
        try window.type("Al")
        let id = records.rows[0].id
        records.close()
        #expect(try vault.fields.values(ofRecord: id)[text.id] == "Al")
        window.close()
    }

    @Test func deletingTheColumnOfAnOpenCell() async throws {
        let text = fields[.text]!
        let controller = try await open(text)
        try window.type("Al")
        // In Settings, which doesn't close the cell.
        records.deleteColumn(text.id)
        try window.type("ice")
        window.window.makeFirstResponder(controller.table)
        #expect(controller.editing == nil)
        #expect(try await eventually { column(text, controller) == -1 })
        #expect(records.problem == nil)
        #expect(records.fields(of: .person).count == 7)
        window.close()
    }

    // MARK: Choosing

    @Test func aCheckboxIsTickedByADoubleClick() async throws {
        let van = fields[.checkbox]!
        _ = try await open(van, row: 1)
        #expect(try saved(van, row: 1) == "1")
        #expect(try await eventually { records.values[van.id]?.count == 1 })
        #expect(try await shown(van, row: 1) == "✓")
        _ = try await open(van, row: 1)
        #expect(try saved(van, row: 1) == nil)
        #expect(records.selection == [records.rows[1].id])
        window.close()
    }

    @Test func aChoiceOpensAMenu() async throws {
        let place = fields[.choice]!
        let controller = try await table()
        var opened: NSMenu?
        controller.openMenu = { menu, _, _ in opened = menu }
        _ = try await open(place)
        var menu = try #require(opened)
        #expect(menu.items.map(\.title) == ["None", "North", "East", "South"])
        #expect(menu.items.first { $0.state == .on }?.title == "None")
        menu.performActionForItem(at: 2)
        #expect(try await eventually { try saved(place) == place.choices[1].id })
        #expect(try await eventually { controller.content.values == records.values })
        #expect(try await shown(place) == "East")
        _ = try await open(place)
        menu = try #require(opened)
        #expect(menu.items.first { $0.state == .on }?.title == "East")
        menu.performActionForItem(at: 0)
        #expect(try saved(place) == nil)
        window.close()
    }

    @Test func severalChoicesOpenAListOfCheckboxes() async throws {
        let skills = fields[.multiChoice]!
        _ = try await open(skills)
        let popover = try #require(try await popover)
        #expect(popover.isShown)
        for name in ["South", "North"] {
            // Wait for SwiftUI to fill the popover.
            #expect(try await eventually { (try? press(name, in: popover)) != nil })
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect(skills.text(try saved(skills)) == "North, South")
        // It stays open, with the row redrawn behind it.
        #expect(popover.isShown)
        #expect(try await eventually { records.values[skills.id]?.count == 1 })
        #expect(try await shown(skills) == "North, South")
        try press("Done", in: popover)
        #expect(try await eventually { !popover.isShown })
        window.close()
    }

    @Test func datesAndLongTextOpenInAPopover() async throws {
        let joined = fields[.date]!, story = fields[.longText]!
        _ = try await open(joined)
        let calendar = try #require(try await popover)
        #expect(calendar.isShown)
        #expect(try saved(joined) == nil)
        _ = try await open(story)
        #expect(!calendar.isShown)
        let editor = try #require(try await popover)
        #expect(editor.isShown)
        // What's typed there is a draft like any other, and closing it saves.
        records.type("one\ntwo", in: story)
        editor.close()
        #expect(try saved(story) == "one\ntwo")
        #expect(try await eventually { records.values[story.id]?.count == 1 })
        #expect(try await shown(story) == "one two")
        // Another column's popover goes when its column does.
        let controller = try await open(joined)
        #expect(controller.popover != nil)
        records.deleteColumn(joined.id)
        #expect(try await eventually { controller.popover == nil })
        window.close()
    }

    // MARK: The header

    @Test func theHeaderHasDrewsColumnsToo() async throws {
        let controller = try await table()
        let menu = try #require(controller.table.headerView?.menu)
        menu.delegate?.menuNeedsUpdate?(menu)
        #expect(menu.items.map(\.title).suffix(4) == ["My url", "", "New Column…", "Edit Columns…"])
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "My text"))
        #expect(!records.isShown(fields[.text]!))
        #expect(try await eventually { controller.table.tableColumns[column(fields[.text]!, controller)].isHidden })
        let draft = ColumnDraft(fields[.number]!)
        draft.name = "Hours"
        #expect(records.save(draft))
        #expect(try await eventually { controller.table.tableColumns[column(fields[.number]!, controller)].title == "Hours" })
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "New Column…"))
        guard case .newColumn(let new) = records.sheet else { Issue.record("No sheet"); return }
        #expect(new.kind == .person)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Edit Columns…"))
        guard case .editColumns = records.sheet else { Issue.record("No list"); return }
        window.close()
    }

    @Test func clickingAHeaderSortsByItsColumn() async throws {
        let number = fields[.number]!
        records.setValue("10", of: number, for: [records.rows[0].id])
        records.setValue("9", of: number, for: [records.rows[1].id])
        let controller = try await table()
        controller.table.sortDescriptors = [try #require(controller.table.tableColumns[column(number, controller)].sortDescriptorPrototype)]
        #expect(records.sort == RecordSort(column: .custom(number.id)))
        #expect(try await eventually { records.rows.map(\.name) == ["Beta", "Alpha"] && controller.content.rows == records.rows })
        #expect(try await shown(number) == "9")
        window.close()
    }
}
