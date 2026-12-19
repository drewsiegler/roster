import AppKit
import RosterKit

/// Shows records in an `NSTableView`. SwiftUI's `Table` is too slow with 10,000 rows.
@MainActor
final class RecordTableController: NSObject {
    /// Everything the table shows.
    struct Content {
        var rows: [RecordRow] = []
        /// Nil until the first list has loaded.
        var section: RecordsModel.Section?
        var columns: [TableLayout.Column] = []
        var sort = RecordSort()
        var selection: Set<String> = []
        var levels: [RecordKind: [EngagementLevel]] = [:]
    }

    /// The text cell that's being edited.
    struct Editing {
        var id: String
        var row: Int
        var field: RecordField
        var isNewRecord: Bool
    }

    let scrollView = NSScrollView()
    let table = RecordTableView()
    /// Selecting and editing go here. Nil in tests that only look at the table.
    weak var records: RecordsModel?
    var protection: ScreenShareProtection?
    /// Opens a cell's menu with the current choice over the cell. Tests replace it, because an open menu stops everything.
    lazy var openMenu: (NSMenu, NSMenuItem?, NSRect) -> Void = { [weak self] menu, current, cell in
        guard let table = self?.table else { return }
        menu.popUp(positioning: current, at: cell.origin, in: table)
    }
    /// How many single rows have been redrawn, for the tests.
    private(set) var reloadedRows = 0

    var content = Content()
    var editing: Editing?
    /// What arrived while a cell was being edited. Rows move only when editing ends.
    var pending: Content?
    /// The open calendar.
    var popover: NSPopover?
    /// True while Tab goes from one cell to the next.
    var isMovingEditor = false
    var isUpdating = false

    override init() {
        super.init()
        table.style = .fullWidth
        table.rowHeight = 24
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        // Autosaving would write to UserDefaults, which isn't encrypted.
        table.autosaveTableColumns = false
        table.setAccessibilityLabel("Records")
        let headerMenu = NSMenu()
        headerMenu.autoenablesItems = false
        headerMenu.delegate = self
        table.headerView?.menu = headerMenu
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        table.menu = menu
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.onReturn = { [weak self] in self?.editSelectedName() }
        table.onWindow = { [weak self] in
            self?.records?.undoManager = $0?.undoManager
            // Otherwise the search field would have the keyboard when Roster unlocks. It's too early to take it now.
            if $0 != nil { Task { await self?.takeKeyboard() } }
        }
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
    }

    private func takeKeyboard() async {
        guard editing == nil else { return }
        table.window?.makeFirstResponder(table)
        // A window that's just opening gives the keyboard to nobody once more.
        try? await Task.sleep(for: .milliseconds(100))
        if let window = table.window, window.firstResponder === window { window.makeFirstResponder(table) }
    }

    func update(_ new: Content) {
        if let editing {
            if new.section == content.section, new.selection == [editing.id] {
                pending = new
                return
            }
            // Drew went somewhere else, and the model has already saved what was typed.
            stopEditing()
        }
        show(new)
    }

    func show(_ new: Content) {
        isUpdating = true
        defer { isUpdating = false }
        let old = content
        let isNewList = new.section != old.section
        let showing = table.rows(in: table.visibleRect)
        let wasInSight = table.selectedRowIndexes.contains { showing.contains($0) }
        content = new
        pending = nil
        if isNewList { popover?.close() }
        if new.columns != old.columns { arrangeColumns(new.columns) }
        let sort = [NSSortDescriptor(key: new.sort.field.rawValue, ascending: new.sort.ascending)]
        if table.sortDescriptors != sort { table.sortDescriptors = sort }

        if isNewList || new.levels != old.levels {
            table.reloadData()
            if isNewList, !new.rows.isEmpty { table.scrollRowToVisible(0) }
        } else if new.rows == old.rows, new.selection == old.selection {
            // Only the columns changed.
            return
        } else if old.rows.count == new.rows.count, zip(old.rows, new.rows).allSatisfy({ $0.id == $1.id }) {
            for row in new.rows.indices where new.rows[row] != old.rows[row] {
                redraw(row)
                reloadedRows += 1
            }
        } else {
            table.reloadData()
        }

        let selection = new.selection
        let selected = selection.isEmpty ? IndexSet() : IndexSet(new.rows.indices.filter { selection.contains(new.rows[$0].id) })
        if table.selectedRowIndexes != selected { table.selectRowIndexes(selected, byExtendingSelection: false) }
        // A row that was in sight stays in sight when a change moves it.
        if selection != old.selection || wasInSight, let first = selected.first { table.scrollRowToVisible(first) }
    }

    /// Writes a row's text again without replacing its views.
    func redraw(_ row: Int) {
        for (index, column) in table.tableColumns.enumerated() {
            guard let cell = table.view(atColumn: index, row: row, makeIfNecessary: false) as? RecordCellView else { continue }
            fill(cell, column, row: row)
        }
    }

    private func fill(_ cell: RecordCellView, _ column: NSTableColumn, row: Int) {
        cell.textField?.stringValue = text(column, row: row)
        let isDimmed = content.rows[row].archivedAt != nil && content.section != .archive
        cell.textField?.textColor = isDimmed ? .secondaryLabelColor : .labelColor
    }

    func field(_ column: NSTableColumn) -> RecordField? { RecordField(rawValue: column.identifier.rawValue) }

    private func text(_ column: NSTableColumn, row: Int) -> String {
        field(column).map { content.rows[row].display($0, levels: content.levels) } ?? ""
    }

    private func arrangeColumns(_ columns: [TableLayout.Column]) {
        if Set(table.tableColumns.map(\.identifier.rawValue)) != Set(columns.map(\.id)) {
            for column in table.tableColumns { table.removeTableColumn(column) }
            for field in columns.compactMap(\.field) {
                let column = NSTableColumn(identifier: .init(field.rawValue))
                column.title = field.title
                column.minWidth = 50
                column.sortDescriptorPrototype = NSSortDescriptor(key: field.rawValue, ascending: true)
                table.addTableColumn(column)
            }
        }
        for (index, column) in columns.enumerated() {
            let current = table.column(withIdentifier: .init(column.id))
            if current != index { table.moveColumn(current, toColumn: index) }
            table.tableColumns[index].width = column.width
            table.tableColumns[index].isHidden = !column.isVisible
        }
    }
}

extension RecordTableController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in table: NSTableView) -> Int { content.rows.count }

    func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, content.rows.indices.contains(row) else { return nil }
        let cell = table.makeView(withIdentifier: column.identifier, owner: nil) as? RecordCellView ?? RecordCellView(identifier: column.identifier)
        fill(cell, column, row: row)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating else { return }
        content.selection = Set(table.selectedRowIndexes.filter(content.rows.indices.contains).map { content.rows[$0].id })
        records?.selection = content.selection
    }
}
