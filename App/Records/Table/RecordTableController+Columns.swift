import AppKit
import RosterKit

/// Clicking, dragging and right-clicking the column headers.
extension RecordTableController {
    func tableView(_ tableView: NSTableView, mouseDownInHeaderOf column: NSTableColumn) { finishEditing() }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard !isUpdating, let first = table.sortDescriptors.first, let column = first.key.flatMap(ColumnID.init) else { return }
        finishEditing()
        content.sort = RecordSort(column: column, ascending: first.ascending)
        records?.sort = content.sort
    }

    func tableViewColumnDidMove(_ notification: Notification) { columnsChanged() }
    func tableViewColumnDidResize(_ notification: Notification) { columnsChanged() }

    private func columnsChanged() {
        guard !isUpdating else { return }
        content.columns = table.tableColumns.compactMap { column in
            id(column).map { .init(id: $0, width: column.width, isVisible: !column.isHidden) }
        }
        records?.arrange(content.columns)
    }

    /// Scrolls to the column that was just added, once it's here.
    func revealNewColumn() {
        guard let id = records?.columnToReveal else { return }
        let column = table.column(withIdentifier: .init(id.rawValue))
        guard column >= 0, !table.tableColumns[column].isHidden else { return }
        records?.columnToReveal = nil
        table.scrollColumnToVisible(column)
    }

    func fillHeaderMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        for column in content.columns {
            let item = ClosureMenuItem(title: title(column.id)) { [weak self] in
                self?.finishEditing()
                self?.records?.setColumn(column.id, isVisible: !column.isVisible)
            }
            item.state = column.isVisible ? .on : .off
            item.isEnabled = column.id != .field(.name)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        if case .kind(let kind) = content.section, kind.hasStances, let records, !records.offeredIssues(for: kind).isEmpty {
            let item = NSMenuItem(title: "Stance on an Issue", action: nil, keyEquivalent: "")
            let issues = NSMenu()
            for issue in records.offeredIssues(for: kind) {
                let isShown = records.isShown(.stance(issue.id), in: kind)
                let item = ClosureMenuItem(title: issue.name) { [weak self] in
                    self?.finishEditing()
                    self?.records?.setShown(!isShown, .stance(issue.id), in: kind)
                }
                item.state = isShown ? .on : .off
                issues.addItem(item)
            }
            item.submenu = issues
            menu.addItem(item)
        }
        menu.addItem(ClosureMenuItem(title: "New Column…") { [weak self] in
            self?.finishEditing()
            self?.records?.askForNewColumn()
        })
        menu.addItem(ClosureMenuItem(title: "Edit Columns…") { [weak self] in
            self?.finishEditing()
            self?.records?.askToEditColumns()
        })
    }
}
