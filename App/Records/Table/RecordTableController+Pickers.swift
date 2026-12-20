import AppKit
import RosterKit
import SwiftUI

/// Double-clicking a cell: typing for text, a menu for choices, a calendar for dates, and a tick for a checkbox.
extension RecordTableController: NSPopoverDelegate {
    @objc func doubleClicked() {
        open(row: table.clickedRow, column: table.clickedColumn)
    }

    func open(row: Int, column: Int) {
        guard content.rows.indices.contains(row), table.tableColumns.indices.contains(column) else { return }
        switch id(table.tableColumns[column]) {
        case .field(let field): open(field, row: row, column: column)
        case .custom(let id): if let field = custom(id) { open(field, row: row, column: column) }
        case .stance(let issueID): openStance(on: issueID, row: row, column: column)
        case nil: break
        }
    }

    private func openStance(on issueID: String, row: Int, column: Int) {
        let record = content.rows[row]
        guard record.kind.hasStances else { return }
        table.scrollRowToVisible(row)
        table.scrollColumnToVisible(column)
        table.selectRowIndexes([row], byExtendingSelection: false)
        guard let records, records.detail?.id == record.id else { return }
        let current = records.stances.first { $0.issue.id == issueID }?.level
        let menu = stanceMenu(on: issueID, current: current, ids: [record.id])
        openMenu(menu, menu.items.first { $0.state == .on }, table.frameOfCell(atColumn: column, row: row))
    }

    private func open(_ field: CustomField, row: Int, column: Int) {
        let record = content.rows[row]
        guard field.kind == record.kind else { return }
        // A popover doesn't open over a cell that's out of sight.
        table.scrollRowToVisible(row)
        table.scrollColumnToVisible(column)
        if field.type.isTypedInPlace { return edit(.custom(field.id), row: row) }
        table.selectRowIndexes([row], byExtendingSelection: false)
        guard let records, let detail = records.detail, detail.id == record.id else { return }
        let cell = table.frameOfCell(atColumn: column, row: row)
        let value = records.detailValues[field.id]
        func set(_ value: String?) { records.setValue(value, of: field, for: [record.id]) }
        switch field.type {
        case .checkbox:
            set(value == nil ? "1" : nil)
        case .choice:
            let menu = NSMenu()
            let current = field.choiceIDs(in: value).first
            for choice in [nil] + field.choices.map(Optional.some) {
                let item = ClosureMenuItem(title: choice?.name ?? "None") { set(choice?.id) }
                item.state = choice?.id == current ? .on : .off
                menu.addItem(item)
            }
            openMenu(menu, menu.items.first { $0.state == .on }, cell)
        case .multiChoice:
            openPopover(for: record.id, at: cell) { done in ChoicesEditor(records: records, field: field, recordID: record.id, onDone: done) }
        case .date:
            openPopover(for: record.id, at: cell) { done in DateEditor(title: field.name, isDay: true, value: value, onChange: set, onDone: done) }
        case .longText:
            openPopover(for: record.id, at: cell) { done in LongTextEditor(records: records, field: field, record: detail, onDone: done) }
        case .text, .number, .url:
            break
        }
    }

    private func open(_ field: RecordField, row: Int, column: Int) {
        let record = content.rows[row]
        // The Archive and tags mix kinds, so a column may not apply to every row.
        guard RecordField.fields(for: record.kind).contains(field) else { return }
        let style = field.style(for: record.kind)
        // A popover doesn't open over a cell that's out of sight.
        table.scrollRowToVisible(row)
        table.scrollColumnToVisible(column)
        switch style {
        case .text where field == .followUpNote && record.followUpOn == nil:
            table.selectRowIndexes([row], byExtendingSelection: false)
            records?.askForFollowUp()
        case .text:
            edit(field, row: row)
        case .choice:
            table.selectRowIndexes([row], byExtendingSelection: false)
            let menu = field == .engagement
                ? engagementMenu(for: record.kind, current: record.engagementRank, ids: [record.id]) : statusMenu(for: record)
            openMenu(menu, menu.items.first { $0.state == .on }, table.frameOfCell(atColumn: column, row: row))
        case .date, .dateTime:
            table.selectRowIndexes([row], byExtendingSelection: false)
            openPopover(for: record.id, at: table.frameOfCell(atColumn: column, row: row)) { done in
                DateEditor(title: field.title, isDay: style == .date, value: record[field]) { [weak self] in
                    self?.records?.edit(field, to: $0, for: [record.id])
                } onDone: { done() }
            }
        case .tags:
            table.selectRowIndexes([row], byExtendingSelection: false)
            guard let records, let detail = records.detail, detail.id == record.id else { return }
            openPopover(for: record.id, at: table.frameOfCell(atColumn: column, row: row)) { done in TagEditor(records: records, record: detail, onDone: done) }
        case .readOnly:
            break
        }
    }

    private func statusMenu(for record: RecordRow) -> NSMenu {
        let menu = NSMenu()
        for status in [nil] + RecordField.statuses.map(Optional.some) {
            let item = ClosureMenuItem(title: status?.capitalized ?? "None") { [weak self] in
                self?.records?.edit(.status, to: status, for: [record.id])
            }
            item.state = status == record.status ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    /// - Parameter content: Gets a closure that closes the popover.
    private func openPopover(for id: String, at cell: NSRect, @ViewBuilder _ content: (@escaping () -> Void) -> some View) {
        guard table.window != nil else { return }
        popover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        // Fading out takes a moment, and it shouldn't still be there over the lock screen.
        popover.animates = false
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: content { [weak popover] in popover?.close() }.background { if let protection { ScreenShareProtected(protection: protection) } })
        popover.show(relativeTo: cell, of: table, preferredEdge: .maxY)
        self.popover = popover
        popoverRecord = id
    }

    func popoverDidClose(_ notification: Notification) {
        guard notification.object as? NSPopover === popover else { return }
        popover = nil
        popoverRecord = nil
        records?.saveDrafts()
    }

    /// Closes anything that's open over the table. What was changed in it is saved already.
    func close() {
        popover?.close()
        popover = nil
        popoverRecord = nil
        hold?.cancel()
        hold = nil
        stopEditing()
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let choose: () -> Void

    init(title: String, action: @escaping () -> Void) {
        choose = action
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Not used from a nib") }

    @objc private func run() { choose() }
}
