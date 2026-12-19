import AppKit
import RosterKit
import SwiftUI

/// Double-clicking a cell: typing for text, a menu for choices, a calendar for dates.
extension RecordTableController: NSPopoverDelegate {
    @objc func doubleClicked() {
        open(row: table.clickedRow, column: table.clickedColumn)
    }

    func open(row: Int, column: Int) {
        guard content.rows.indices.contains(row), table.tableColumns.indices.contains(column),
              let field = field(table.tableColumns[column]) else { return }
        let record = content.rows[row]
        // The Archive and tags mix kinds, so a column may not apply to every row.
        guard RecordField.fields(for: record.kind).contains(field) else { return }
        let style = field.style(for: record.kind)
        switch style {
        case .text:
            edit(field, row: row)
        case .choice:
            table.selectRowIndexes([row], byExtendingSelection: false)
            let menu = choices(for: field, of: record)
            openMenu(menu, menu.items.first { $0.state == .on }, table.frameOfCell(atColumn: column, row: row))
        case .date, .dateTime:
            table.selectRowIndexes([row], byExtendingSelection: false)
            openCalendar(for: field, of: record, isDay: style == .date, at: table.frameOfCell(atColumn: column, row: row))
        case .tags, .readOnly:
            break
        }
    }

    private func choices(for field: RecordField, of record: RecordRow) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, isCurrent: Bool, _ choose: @escaping () -> Void) {
            let item = ClosureMenuItem(title: title, action: choose)
            item.state = isCurrent ? .on : .off
            menu.addItem(item)
        }
        if field == .engagement {
            func addLevel(_ level: EngagementLevel?) {
                add(level?.name ?? "None", isCurrent: level?.rank == record.engagementRank) { [weak self] in
                    self?.records?.setEngagement(level?.rank, for: [record.id])
                }
            }
            let levels = content.levels[record.kind] ?? []
            addLevel(nil)
            for level in levels where !level.isAdversarial { addLevel(level) }
            let adversarial = levels.filter(\.isAdversarial)
            if !adversarial.isEmpty { menu.addItem(.sectionHeader(title: "Adversarial")) }
            // Mildest first, like the other ladder.
            for level in adversarial.reversed() { addLevel(level) }
        } else {
            for status in [nil] + RecordField.statuses.map(Optional.some) {
                add(status?.capitalized ?? "None", isCurrent: status == record.status) { [weak self] in
                    self?.records?.edit(field, to: status, for: [record.id])
                }
            }
        }
        return menu
    }

    private func openCalendar(for field: RecordField, of record: RecordRow, isDay: Bool, at cell: NSRect) {
        guard table.window != nil else { return }
        popover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        let calendar = DateEditor(title: field.title, isDay: isDay, value: record[field]) { [weak self] in
            self?.records?.edit(field, to: $0, for: [record.id])
        } onDone: { [weak popover] in
            popover?.close()
        }
        popover.contentViewController = NSHostingController(
            rootView: calendar.background { if let protection { ScreenShareProtected(protection: protection) } })
        popover.show(relativeTo: cell, of: table, preferredEdge: .maxY)
        self.popover = popover
    }

    func popoverDidClose(_ notification: Notification) {
        if notification.object as? NSPopover === popover { popover = nil }
    }

    /// Closes anything that's open over the table. What was changed in it is saved already.
    func close() {
        popover?.close()
        popover = nil
        stopEditing()
    }
}

private final class ClosureMenuItem: NSMenuItem {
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
