import AppKit
import RosterKit

/// Clicking, dragging and right-clicking the column headers.
extension RecordTableController: NSMenuDelegate {
    func tableView(_ tableView: NSTableView, mouseDownInHeaderOf column: NSTableColumn) { finishEditing() }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard !isUpdating, let first = table.sortDescriptors.first, let field = first.key.flatMap(RecordField.init) else { return }
        finishEditing()
        content.sort = RecordSort(field: field, ascending: first.ascending)
        records?.sort = content.sort
    }

    func tableViewColumnDidMove(_ notification: Notification) { columnsChanged() }
    func tableViewColumnDidResize(_ notification: Notification) { columnsChanged() }

    private func columnsChanged() {
        guard !isUpdating else { return }
        content.columns = table.tableColumns.map { .init(id: $0.identifier.rawValue, width: $0.width, isVisible: !$0.isHidden) }
        records?.arrange(content.columns)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for column in content.columns {
            guard let field = column.field else { continue }
            let item = ClosureMenuItem(title: field.title) { [weak self] in
                self?.finishEditing()
                self?.records?.setColumn(field, isVisible: !column.isVisible)
            }
            item.state = column.isVisible ? .on : .off
            item.isEnabled = field != .name
            menu.addItem(item)
        }
    }
}
