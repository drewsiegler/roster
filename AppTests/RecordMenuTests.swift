import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Right-clicking the table, and ⌘⌫.
@MainActor
struct RecordMenuTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let controller: RecordTableController
    private let window: NSWindow

    init() async throws {
        vault = try TestVault()
        for name in ["A", "B", "C"] { _ = try vault.records.create(.org, name: name) }
        records = RecordsModel(database: vault.database)
        records.section = .kind(.org)
        window = NSWindow(contentViewController: NSHostingController(rootView: RecordTable(records: records).frame(width: 900, height: 300)))
        window.closeCleanly()
        let window = window
        func find(_ view: NSView?) -> RecordTableView? { view as? RecordTableView ?? view?.subviews.lazy.compactMap(find).first }
        #expect(try await eventually { find(window.contentView)?.numberOfRows == 3 })
        controller = try #require(find(window.contentView)?.delegate as? RecordTableController)
    }

    private func menu(clicking row: Int) -> NSMenu {
        let menu = NSMenu()
        controller.fill(menu, clicking: row)
        return menu
    }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.filter { !$0.isSeparatorItem }.map(\.title) }
    private func choose(_ title: String, in menu: NSMenu) { menu.performActionForItem(at: menu.indexOfItem(withTitle: title)) }
    private var selected: [String] { records.rows.filter { records.selection.contains($0.id) }.map(\.name) }

    @Test func rightClickingSomeoneWithAnAddressOffersToUseIt() async throws {
        var opened: [String] = []
        records.openURL = { opened.append($0.absoluteString); return true }
        let ids = records.rows.map(\.id)
        try vault.records.setText("b@example.org", of: .email, for: [ids[1]])
        try vault.records.setText("1 Example Way", of: .address, for: [ids[1]])
        #expect(try await eventually { records.rows[1].email != nil && records.rows[1].address != nil })
        #expect(!titles(menu(clicking: 0)).contains("Write Email…"))
        let second = menu(clicking: 1)
        #expect(titles(second).contains("Write Email…") && titles(second).contains("Open in Maps"))
        #expect(opened.isEmpty)
        choose("Write Email…", in: second)
        choose("Open in Maps", in: second)
        #expect(opened == ["mailto:b@example.org", "maps://?q=1%20Example%20Way"])
        // Not for several at once.
        records.selection = Set(ids)
        #expect(try await eventually { controller.table.selectedRowIndexes.count == 3 })
        #expect(!titles(menu(clicking: 1)).contains("Write Email…") && !titles(menu(clicking: 1)).contains("Open in Maps"))
    }

    @Test func rightClickingOffersWhatFits() async throws {
        #expect(controller.table.menu?.delegate === controller)
        #expect(titles(menu(clicking: -1)) == [])
        let first = menu(clicking: 0)
        #expect(titles(first) == ["Log Interaction…", "Set Follow-up…", "Add Tags…", "Link to…", "Set Engagement", "Set Stance…", "Archive"])
        #expect(selected == ["A"])
        let levels = try #require(first.item(withTitle: "Set Engagement")?.submenu)
        #expect(titles(levels).first == "None" && titles(levels).contains("Adversarial") && levels.items.count == 12)
        choose("Friendly", in: levels)
        #expect(records.detail?.engagementRank == 2)
        choose("Archive", in: first)
        #expect(try await eventually { records.rows.map(\.name) == ["B", "C"] })

        records.section = .archive
        #expect(try await eventually { controller.content.section == .archive && controller.content.rows.count == 1 })
        #expect(titles(menu(clicking: 0)) == ["Log Interaction…", "Set Follow-up…", "Add Tags…", "Link to…", "Set Engagement", "Set Stance…", "Restore", "Delete Forever…"])
        window.close()
    }

    /// Whatever a right-click does can be done without a mouse.
    @Test func everyRightClickActionIsInAMenu() async throws {
        #expect(try await eventually { NSApp.mainMenu?.item(withTitle: "Records")?.submenu?.items.isEmpty == false })
        let bar = ["View", "Records"].flatMap { title -> [String] in
            guard let menu = NSApp.mainMenu?.item(withTitle: title)?.submenu else { return [] }
            menu.delegate?.menuNeedsUpdate?(menu)
            menu.update()
            return titles(menu)
        }
        // A menu that can show in a screen share says a little less.
        let inTheBar = ["Log Interaction with Selected…": "Log Interaction…", "Set Engagement": "Set Engagement…", "Open Spectrum": "Spectrum"]
        _ = try vault.records.create(.issue, name: "Rent")
        for id in records.rows.map(\.id) { _ = try vault.records.setFollowUp(FollowUp(on: "2027-01-01"), for: [id]) }
        #expect(try await eventually { controller.content.rows.allSatisfy { $0.followUpOn != nil } })
        records.selection = Set(records.rows.map(\.id))
        #expect(try await eventually { controller.table.selectedRowIndexes.count == 3 && records.canMerge })
        var seen = Set(titles(menu(clicking: 0)))
        #expect(seen.isSuperset(of: ["Log Interaction with Selected…", "Follow-up Done", "Merge…", "Archive"]))
        try vault.records.archive([records.rows[0].id])
        for section in [RecordsModel.Section.archive, .kind(.issue)] {
            records.section = section
            #expect(try await eventually { controller.content.section == section && controller.content.rows.count == 1 })
            seen.formUnion(titles(menu(clicking: 0)))
        }
        #expect(seen.isSuperset(of: ["Restore", "Delete Forever…", "Open Spectrum"]))
        for title in seen { #expect(bar.contains(inTheBar[title] ?? title), "\(title)") }
        // Of the headings' menu, the rest is columns to show or hide, which Edit Columns… does too.
        let header = NSMenu()
        controller.fillHeaderMenu(header)
        for title in ["New Column…", "Edit Columns…"] { #expect(titles(header).contains(title) && bar.contains(title)) }
        window.close()
    }

    @Test func rightClickingAnIssueOpensItsSpectrum() async throws {
        let rent = try vault.records.create(.issue, name: "Rent").id
        records.section = .kind(.issue)
        #expect(try await eventually { controller.content.section == .kind(.issue) && controller.content.rows.count == 1 })
        let menu = menu(clicking: 0)
        #expect(titles(menu) == ["Log Interaction…", "Set Follow-up…", "Add Tags…", "Link to…", "Open Spectrum", "Archive"])
        choose("Open Spectrum", in: menu)
        #expect(records.section == .spectrum(rent))
        window.close()
    }

    @Test func rightClickingSeveralOffersToMergeThem() async throws {
        controller.table.selectRowIndexes([0, 1], byExtendingSelection: false)
        let menu = menu(clicking: 1)
        #expect(titles(menu).suffix(2) == ["Merge…", "Archive"])
        choose("Merge…", in: menu)
        guard case .merge(let entry) = records.sheet else { Issue.record("No Merge sheet"); return }
        #expect(Set(entry.merge.ids) == Set(records.rows.prefix(2).map(\.id)))
        window.close()
    }

    /// The way every Mac table does it.
    @Test func rightClickingASelectedRowKeepsTheSelection() async throws {
        controller.table.selectRowIndexes([0, 1], byExtendingSelection: false)
        choose("Add Tags…", in: menu(clicking: 1))
        #expect(records.sheet == .addTags(ids: records.rows.prefix(2).map(\.id)))
        _ = menu(clicking: 2)
        #expect(selected == ["C"])
        window.close()
    }

    @Test func rightClickingSavesTheOpenCell() async throws {
        window.makeFirstResponder(controller.table)
        controller.edit(.name, row: 0)
        (window.firstResponder as? NSTextView)?.insertText("Alpha", replacementRange: NSRange(location: NSNotFound, length: 0))
        _ = menu(clicking: 1)
        #expect(controller.editing == nil)
        #expect(try vault.records.record(id: records.rows[0].id)?.name == "Alpha")
        window.close()
    }

    // MARK: Rows that are about to move

    /// Renames A to Z and presses Tab, so the rows are about to become B, C, Z but still show A's row first.
    private func renameFirstRow() async throws {
        window.makeFirstResponder(controller.table)
        controller.edit(.name, row: 0)
        (window.firstResponder as? NSTextView)?.insertText("Z", replacementRange: NSRange(location: 0, length: 1))
        #expect(controller.control(NSTextField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.insertTab)))
        #expect(controller.editing != nil)
        #expect(try await eventually { controller.pending?.rows.map(\.name) == ["B", "C", "Z"] })
        #expect(controller.content.rows.map(\.name) == ["Z", "B", "C"])
    }

    @Test func rightClickingWhileRowsWaitToMoveActsOnTheClickedRecord() async throws {
        try await renameFirstRow()
        let menu = menu(clicking: 1)
        #expect(selected == ["B"])
        choose("Archive", in: menu)
        #expect(try await eventually { records.rows.map(\.name) == ["C", "Z"] })
        window.close()
    }

    /// The window gives the table the keyboard before the table finds out which row was clicked.
    @Test func clickingWhileRowsWaitToMoveSelectsTheClickedRecord() async throws {
        controller.isClicking = { true }
        try await renameFirstRow()
        window.makeFirstResponder(controller.table)
        controller.table.selectRowIndexes([1], byExtendingSelection: false)
        #expect(selected == ["B"])
        // The second half of a double-click lands on the same row.
        try await Task.sleep(for: .milliseconds(100))
        controller.open(row: 1, column: controller.table.column(withIdentifier: .init("name")))
        #expect(controller.editing?.id == records.rows.first { $0.name == "B" }?.id)
        window.makeFirstResponder(controller.table)
        #expect(try await eventually { controller.content.rows.map(\.name) == ["B", "C", "Z"] })
        #expect(controller.table.selectedRowIndexes == [0])
        #expect(selected == ["B"])
        window.close()
    }

    /// The same, when the new rows arrive after the click.
    @Test func rowsStayPutBetweenTheClicksOfADoubleClick() async throws {
        controller.isClicking = { true }
        window.makeFirstResponder(controller.table)
        controller.edit(.name, row: 0)
        (window.firstResponder as? NSTextView)?.insertText("Z", replacementRange: NSRange(location: 0, length: 1))
        window.makeFirstResponder(controller.table)
        controller.table.selectRowIndexes([1], byExtendingSelection: false)
        #expect(try await eventually { records.rows.map(\.name) == ["B", "C", "Z"] })
        try await Task.sleep(for: .milliseconds(50))
        #expect(controller.content.rows.map(\.name) == ["Z", "B", "C"])
        #expect(try await eventually { controller.content.rows.map(\.name) == ["B", "C", "Z"] })
        #expect(selected == ["B"])
        window.close()
    }

    /// Choosing from a menu doesn't move the cursor out of a cell.
    @Test func aFilterShowsWhileACellIsOpen() async throws {
        try vault.records.setEngagement(2, for: [records.rows[0].id])
        #expect(try await eventually { controller.content.rows[0].engagementRank == 2 })
        window.makeFirstResponder(controller.table)
        controller.edit(.name, row: 0)
        (window.firstResponder as? NSTextView)?.insertText("Alpha", replacementRange: NSRange(location: 0, length: 1))
        records.query.engagement = .atLeast(1)
        #expect(try await eventually { controller.content.rows.map(\.name) == ["Alpha"] })
        #expect(controller.editing == nil)
        #expect(try vault.records.record(id: records.rows[0].id)?.name == "Alpha")
        window.close()
    }

    @Test func aPopoverClosesWhenItsRecordDoes() async throws {
        let tags = controller.table.column(withIdentifier: .init("tags"))
        window.orderFront(nil)
        controller.open(row: 0, column: tags)
        #expect(controller.popover != nil)
        records.newRecord()
        #expect(try await eventually { controller.popover == nil })
        controller.open(row: 0, column: tags)
        #expect(controller.popover != nil)
        controller.table.selectRowIndexes([1], byExtendingSelection: false)
        #expect(controller.popover == nil)
        window.close()
    }

    @Test func archivedRowsAreDimmed() async throws {
        let second = records.rows[1].id
        try vault.records.archive([second])
        records.query.scope = .includingArchived
        #expect(try await eventually { controller.content.rows.first { $0.id == second }?.archivedAt != nil })
        let colors = (0..<3).map { (controller.table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.textColor }
        #expect(colors == [.labelColor, .secondaryLabelColor, .labelColor])
        // All of them are archived there, so it would mean nothing.
        records.section = .archive
        #expect(try await eventually { controller.content.section == .archive && controller.content.rows.count == 1 })
        #expect((controller.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSTableCellView)?.textField?.textColor == .labelColor)
        window.close()
    }

    // MARK: ⌘⌫

    private func key(_ code: UInt16, _ characters: String) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    /// The menu gets ⌘⌫ before the text does, so without help it would archive the record Drew is writing about.
    @Test func commandDeleteWhileTypingDeletesText() throws {
        let text = NSTextView(frame: .init(x: 0, y: 0, width: 200, height: 50))
        text.string = "First line\nSecond line"
        text.setSelectedRange(NSRange(location: 17, length: 0))
        records.selection = [records.rows[0].id]
        RosterCommands.archive(records, event: try key(51, "\u{7F}"), responder: text)
        #expect(text.string == "First line\n line")
        #expect(try vault.records.record(id: records.rows[0].id)?.archivedAt == nil)
        // Choosing it from the menu with the mouse means the record.
        let archived = records.rows[0].id
        RosterCommands.archive(records, event: nil, responder: text)
        #expect(try vault.records.record(id: archived)?.archivedAt != nil)
        #expect(text.string == "First line\n line")
        window.close()
    }

    @Test func commandDeleteInSettingsArchivesNothing() async throws {
        let app = try #require(NSApp.mainMenu?.items.first?.submenu)
        app.delegate?.menuNeedsUpdate?(app)
        let settings = try #require(app.items.firstIndex { $0.title.hasPrefix("Settings") })
        app.performActionForItem(at: settings)
        let table = controller.table.window
        #expect(try await eventually { NSApp.windows.contains { $0 !== table && RosterCommands.isSettings($0) } })
        let window = try #require(NSApp.windows.first { RosterCommands.isSettings($0) })
        #expect(!RosterCommands.isSettings(table) && NSApp.windows.filter { RosterCommands.isSettings($0) }.count == 1)
        records.selection = [records.rows[0].id]
        RosterCommands.archive(records, event: try key(51, "\u{7F}"), responder: window)
        #expect(try vault.records.record(id: records.rows[0].id)?.archivedAt == nil)
        // A sheet on Settings counts too.
        let sheet = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: .titled, backing: .buffered, defer: false)
        sheet.closeCleanly()
        window.beginSheet(sheet, completionHandler: nil)
        #expect(RosterCommands.isSettings(sheet))
        window.endSheet(sheet)
        window.close()
        self.window.close()
    }

    @Test func commandDeleteInTheTableArchives() throws {
        let first = records.rows[0].id
        records.selection = [first]
        RosterCommands.archive(records, event: try key(51, "\u{7F}"), responder: controller.table)
        #expect(try vault.records.record(id: first)?.archivedAt != nil)
        window.close()
    }
}
