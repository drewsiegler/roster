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
        /// What the rows were found with.
        var query = RecordQuery()
        var columns: [TableLayout.Column] = []
        var sort = RecordSort()
        var selection: Set<String> = []
        var levels: [RecordKind: [EngagementLevel]] = [:]
        /// The columns Drew added, for every kind.
        var fields: [CustomField] = []
        /// What's in the ones that show, by column ID and then by record ID.
        var values: [String: [String: String]] = [:]
        var issues: [RecordMatch] = []
        /// What's in the stance columns, by issue ID and then by record ID.
        var stances: [String: [String: StanceLevel]] = [:]
    }

    /// The text cell that's being edited.
    struct Editing {
        var id: String
        var row: Int
        var column: ColumnID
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
    /// True while Drew is clicking. Tests replace it, because macOS ignores clicks in an app that isn't in front.
    var isClicking: () -> Bool = { NSApp.currentEvent?.type == .leftMouseDown }
    /// How many single rows have been redrawn, for the tests.
    private(set) var reloadedRows = 0

    var content = Content()
    var editing: Editing?
    /// What arrived while the rows had to stay where they are: while a cell is being edited, and during a double-click.
    var pending: Content?
    /// Set while a click that ended editing may become a double-click.
    var hold: Task<Void, Never>?
    /// The open calendar or other editor, and whose it is.
    var popover: NSPopover?
    var popoverRecord: String?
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
            if new.section == content.section, new.query == content.query, new.selection == [editing.id] {
                pending = new
                return
            }
            // Drew went somewhere else, and the model has already saved what was typed.
            stopEditing()
        } else if hold != nil, new.section == content.section, new.query == content.query, new.selection == content.selection {
            pending = new
            return
        }
        show(new)
    }

    /// Keeps the rows where they are until a double-click would be over, so both clicks land on the same record.
    func holdRows() {
        hold?.cancel()
        hold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            guard let self, !Task.isCancelled else { return }
            hold = nil
            if editing == nil { showPending() }
        }
    }

    func showPending() {
        if hold == nil, let pending { show(pending) }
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
        if isNewList || new.selection != popoverRecord.map({ [$0] }) || new.fields != old.fields { popover?.close() }
        if isNewList {
            // While there are rows, macOS redoes each one on screen for every column that changes.
            content.rows = []
            table.reloadData()
        }
        if new.columns != old.columns || new.fields != old.fields || new.issues != old.issues { arrangeColumns(new.columns) }
        content.rows = new.rows
        let sort = [NSSortDescriptor(key: new.sort.column.rawValue, ascending: new.sort.ascending)]
        if table.sortDescriptors != sort { table.sortDescriptors = sort }

        if isNewList || new.levels != old.levels || new.fields != old.fields {
            table.reloadData()
            if isNewList, !new.rows.isEmpty { table.scrollRowToVisible(0) }
        } else if new.rows == old.rows, new.selection == old.selection {
            // Only the columns changed, or what's in them.
            if new.values != old.values || new.stances != old.stances { redrawValues() }
            return
        } else if old.rows.count == new.rows.count, zip(old.rows, new.rows).allSatisfy({ $0.id == $1.id }) {
            for row in new.rows.indices where new.rows[row] != old.rows[row] {
                redraw(row)
                reloadedRows += 1
            }
            if new.values != old.values || new.stances != old.stances { redrawValues() }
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

    /// Only rows that have views need it. The rest get theirs when they scroll into sight.
    private func redrawValues() { table.enumerateAvailableRowViews { _, row in self.redraw(row) } }

    private func fill(_ cell: RecordCellView, _ column: NSTableColumn, row: Int) {
        cell.textField?.stringValue = text(column, row: row)
        let isDimmed = content.rows[row].archivedAt != nil && content.section != .archive
        cell.textField?.textColor = isDimmed ? .secondaryLabelColor : .labelColor
        cell.textField?.alignment = column.headerCell.alignment
        cell.isMarkedArchived = isDimmed && id(column) == .field(.name)
    }

    func id(_ column: NSTableColumn) -> ColumnID? { ColumnID(rawValue: column.identifier.rawValue) }

    func custom(_ id: String) -> CustomField? { content.fields.first { $0.id == id } }

    private func text(_ column: NSTableColumn, row: Int) -> String {
        let record = content.rows[row]
        return switch id(column) {
        case .field(let field): record.display(field, levels: content.levels)
        case .custom(let id): custom(id)?.text(content.values[id]?[record.id]) ?? ""
        case .stance(let issueID): content.stances[issueID]?[record.id]?.title ?? ""
        case nil: ""
        }
    }

    func title(_ column: ColumnID) -> String {
        switch column {
        case .field(let field): field.title
        case .custom(let id): custom(id)?.name ?? ""
        case .stance(let issueID): content.issues.first { $0.id == issueID }?.stanceTitle ?? ""
        }
    }

    private func arrangeColumns(_ columns: [TableLayout.Column]) {
        if Set(table.tableColumns.map(\.identifier.rawValue)) != Set(columns.map(\.id.rawValue)) {
            for column in table.tableColumns { table.removeTableColumn(column) }
            for id in columns.map(\.id) {
                let column = NSTableColumn(identifier: .init(id.rawValue))
                column.minWidth = 50
                column.sortDescriptorPrototype = NSSortDescriptor(key: id.rawValue, ascending: true)
                if let field = id.customID.flatMap(custom), field.type == .number { column.headerCell.alignment = .right }
                table.addTableColumn(column)
            }
        }
        for (index, column) in columns.enumerated() {
            let current = table.column(withIdentifier: .init(column.id.rawValue))
            if current != index { table.moveColumn(current, toColumn: index) }
            table.tableColumns[index].title = title(column.id)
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
        if content.selection != popoverRecord.map({ [$0] }) { popover?.close() }
        records?.selection = content.selection
    }
}
