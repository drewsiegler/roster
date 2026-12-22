import AppKit
import RosterKit

/// The menus that open on a right-click.
extension RecordTableController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === table.menu { fill(menu, clicking: table.clickedRow) } else { fillHeaderMenu(menu) }
    }

    /// - Parameter row: -1 for the empty space under the rows.
    func fill(_ menu: NSMenu, clicking row: Int) {
        menu.removeAllItems()
        // Closing the open cell can move the rows, so remember which record was clicked and not just where.
        let clicked = content.rows.indices.contains(row) ? content.rows[row].id : nil
        finishEditing()
        guard let records, let row = content.rows.firstIndex(where: { $0.id == clicked }) else { return }
        if !table.selectedRowIndexes.contains(row) { table.selectRowIndexes([row], byExtendingSelection: false) }

        func add(_ title: String, _ action: @escaping () -> Void) { menu.addItem(ClosureMenuItem(title: title, action: action)) }
        add(table.selectedRowIndexes.count > 1 ? "Log Interaction with Selected…" : "Log Interaction…") { records.askToLog() }
        add("Set Follow-up…") { records.askForFollowUp() }
        if records.canFinishFollowUp { add("Follow-up Done") { records.finishFollowUps() } }
        if records.canWriteEmail { add("Write Email…") { records.writeEmail() } }
        if records.canOpenMap { add("Open in Maps") { records.openMap() } }
        menu.addItem(.separator())
        add("Add Tags…") { records.askForTags() }
        add("Link to…") { records.askToLink() }
        if let kind = records.ladder {
            let ranks = Set(records.targets.map(\.engagementRank))
            let item = NSMenuItem(title: "Set Engagement", action: nil, keyEquivalent: "")
            item.submenu = engagementMenu(for: kind, current: ranks.count == 1 ? ranks.first! : .some(0), ids: records.targets.map(\.id))
            menu.addItem(item)
        }
        if records.canSetStance { add("Set Stance…") { records.askForStance() } }
        if records.canOpenSpectrum { add("Open Spectrum") { records.openSpectrum() } }
        menu.addItem(.separator())
        if records.canMerge { add("Merge…") { records.askToMerge() } }
        if records.canArchive { add("Archive") { records.archiveTargets() } }
        if records.canRestore { add("Restore") { records.restoreTargets() } }
        if records.canDeleteForever { add("Delete Forever…") { records.askToDeleteForever() } }
    }

    /// - Parameter current: Nil for Unknown, which isn't in the menu. Only deleting the history brings that back.
    func stanceMenu(on issueID: String, current: StanceLevel?, ids: [String]) -> NSMenu {
        let menu = NSMenu()
        for level in StanceLevel.menuOrder {
            let item = ClosureMenuItem(title: level.title) { [weak self] in self?.records?.setStance(level, on: issueID, for: ids) }
            item.state = level == current ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    /// - Parameter current: The level to check. 0 checks nothing, for records that don't share one.
    func engagementMenu(for kind: RecordKind, current: Int?, ids: [String]) -> NSMenu {
        let menu = NSMenu()
        func add(_ level: EngagementLevel?) {
            let item = ClosureMenuItem(title: level?.name ?? "None") { [weak self] in
                self?.records?.setEngagement(level?.rank, for: ids)
            }
            item.state = level?.rank == current ? .on : .off
            menu.addItem(item)
        }
        let levels = content.levels[kind] ?? []
        add(nil)
        for level in levels where !level.isAdversarial { add(level) }
        let adversarial = levels.filter(\.isAdversarial)
        if !adversarial.isEmpty { menu.addItem(.sectionHeader(title: "Adversarial")) }
        // Mildest first, like the other ladder.
        for level in adversarial.reversed() { add(level) }
        return menu
    }
}
