import AppKit
import RosterKit

/// Shows records in an `NSTableView`. SwiftUI's `Table` is too slow with 10,000 rows.
@MainActor
final class RecordTableController: NSObject {
    let scrollView = NSScrollView()
    let table = NSTableView()
    /// Called with record IDs when Drew selects something, but not when `update` does.
    var onSelect: (Set<String>) -> Void = { _ in }
    /// How many single rows have been redrawn, for the tests.
    private(set) var reloadedRows = 0

    private var rows: [RecordRow] = []
    private var section: RecordsModel.Section?
    private var selection: Set<String> = []
    private var levels: [RecordKind: [EngagementLevel]] = [:]
    private var isUpdating = false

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
        table.dataSource = self
        table.delegate = self
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
    }

    func update(
        rows newRows: [RecordRow], section newSection: RecordsModel.Section, selection newSelection: Set<String>,
        levels newLevels: [RecordKind: [EngagementLevel]]
    ) {
        isUpdating = true
        defer { isUpdating = false }
        let oldRows = rows
        let isNewList = newSection != section
        let isNewSelection = newSelection != selection
        rows = newRows
        section = newSection
        selection = newSelection

        if isNewList || newLevels != levels {
            levels = newLevels
            if isNewList { setColumns(newSection.columns) }
            table.reloadData()
            if isNewList, !rows.isEmpty { table.scrollRowToVisible(0) }
        } else if oldRows.count == rows.count, zip(oldRows, rows).allSatisfy({ $0.id == $1.id }) {
            let changed = IndexSet(rows.indices.filter { rows[$0] != oldRows[$0] })
            if !changed.isEmpty {
                table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(table.tableColumns.indices))
                reloadedRows += changed.count
            }
        } else {
            table.reloadData()
        }

        let selected = selection.isEmpty ? IndexSet() : IndexSet(rows.indices.filter { selection.contains(rows[$0].id) })
        if table.selectedRowIndexes != selected { table.selectRowIndexes(selected, byExtendingSelection: false) }
        if isNewSelection, let first = selected.first { table.scrollRowToVisible(first) }
    }

    private func setColumns(_ fields: [RecordField]) {
        for column in table.tableColumns { table.removeTableColumn(column) }
        for field in fields {
            let column = NSTableColumn(identifier: .init(field.rawValue))
            column.title = field.title
            column.width = field.columnWidth
            column.minWidth = 50
            table.addTableColumn(column)
        }
    }
}

extension RecordTableController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in table: NSTableView) -> Int { rows.count }

    func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, let field = RecordField(rawValue: column.identifier.rawValue), rows.indices.contains(row) else { return nil }
        let cell = table.makeView(withIdentifier: column.identifier, owner: nil) as? NSTableCellView ?? makeCell(column.identifier)
        cell.textField?.stringValue = rows[row].display(field, levels: levels)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating else { return }
        selection = Set(table.selectedRowIndexes.filter(rows.indices.contains).map { rows[$0].id })
        onSelect(selection)
    }

    private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
