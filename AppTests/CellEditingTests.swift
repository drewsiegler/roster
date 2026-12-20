import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Sends keys and clicks to the real table, the way Drew would.
@MainActor
struct CellEditingTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: NSWindow

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private enum Key {
        case enter, tab, backtab, escape, down, letter(String)

        var parts: (characters: String, code: UInt16, flags: NSEvent.ModifierFlags) {
            switch self {
            case .enter: ("\r", 36, [])
            case .tab: ("\t", 48, [])
            case .backtab: ("\u{19}", 48, .shift)
            case .escape: ("\u{1B}", 53, [])
            case .down: ("\u{F701}", 125, [.function, .numericPad])
            case .letter(let letter): (letter, 0, [])
            }
        }
    }

    init() throws {
        vault = try TestVault()
        for name in ["Alpha", "Beta", "Gamma"] { _ = try vault.records.create(.person, name: name) }
        let records = RecordsModel(database: vault.database)
        self.records = records
        window = KeyWindow(contentViewController: NSHostingController(rootView: VStack {
            RecordTable(records: records).frame(width: 900, height: 300)
            TextField("Somewhere else", text: .constant(""))
        }))
        window.closeCleanly()
        window.makeKeyAndOrderFront(nil)
        records.undoManager = window.undoManager
    }

    // MARK: Helpers

    private func table() async throws -> NSTableView {
        func find(_ view: NSView?) -> NSTableView? { view as? NSTableView ?? view?.subviews.lazy.compactMap(find).first }
        #expect(try await eventually { find(window.contentView)?.numberOfRows == records.rows.count && !records.rows.isEmpty })
        return try #require(find(window.contentView))
    }

    /// The table with one row selected and the keyboard in it.
    private func table(selecting name: String) async throws -> NSTableView {
        let table = try await table()
        window.makeFirstResponder(table)
        let row = try #require(records.rows.firstIndex { $0.name == name })
        table.selectRowIndexes([row], byExtendingSelection: false)
        #expect(records.detail?.name == name)
        return table
    }

    private func press(_ keys: Key...) throws {
        for key in keys {
            let (characters, code, flags) = key.parts
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code)
            window.sendEvent(try #require(event))
        }
    }

    /// macOS ignores clicks in a test app that isn't in front, so this does what a double-click sets off.
    private func doubleClick(_ table: NSTableView, row: Int, column: String) throws {
        let controller = try #require(table.delegate as? RecordTableController)
        #expect(table.target === controller)
        #expect(table.doubleAction == #selector(RecordTableController.doubleClicked))
        controller.open(row: row, column: table.column(withIdentifier: .init(column)))
    }

    private var editor: NSTextView? {
        (window.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0 : nil }
    }

    private func type(_ text: String) throws {
        try #require(editor).insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func saved(_ name: String) throws -> RecordRow? {
        try vault.records.rows(RecordQuery()).first { $0.name == name }
    }

    private func text(_ table: NSTableView, row: Int, column: String) -> String? {
        let column = table.column(withIdentifier: .init(column))
        return (table.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue
    }

    // MARK: Keys

    @Test func returnEditsTheName() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter)
        #expect(editor?.string == "Beta")
        #expect(editor?.selectedRange() == NSRange(location: 0, length: 4))
        try type("Bravo")
        // The detail column shows it too, but nothing is saved yet.
        #expect(records.text(of: .name) == "Bravo")
        #expect(try saved("Bravo") == nil)
        try press(.enter)
        #expect(window.firstResponder === table)
        #expect(try saved("Bravo") != nil)
        #expect(try await eventually { records.rows.map(\.name) == ["Alpha", "Bravo", "Gamma"] && text(table, row: 1, column: "name") == "Bravo" })
        window.close()
    }

    @Test func tabSavesAndMovesOn() async throws {
        _ = try await table(selecting: "Beta")
        try press(.enter)
        try type("Bravo")
        try press(.tab)
        // Engagement and tags aren't text, so email is after pronouns.
        try type("they/them")
        try press(.tab)
        try type("b@example.org")
        try press(.tab)
        try type("555-0100")
        #expect(try saved("Bravo")?.email == "b@example.org")
        try press(.tab)
        #expect(try saved("Bravo")?.phone == "555-0100")
        #expect(editor?.string == "Bravo")
        window.close()
    }

    @Test func shiftTabGoesBack() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter, .backtab)
        try type("555-0100")
        try press(.backtab)
        try type("b@example.org")
        try press(.enter)
        #expect(try saved("Beta")?.phone == "555-0100")
        #expect(try saved("Beta")?.email == "b@example.org")
        #expect(window.firstResponder === table)
        window.close()
    }

    @Test func escapeKeepsTheOldValue() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter)
        try type("Oops")
        try press(.escape)
        #expect(window.firstResponder === table)
        #expect(text(table, row: 1, column: "name") == "Beta")
        #expect(records.text(of: .name) == "Beta")
        #expect(try saved("Beta") != nil)
        window.close()
    }

    @Test func arrowsWorkAfterEditing() async throws {
        let table = try await table(selecting: "Alpha")
        try press(.enter)
        try type("Able")
        try press(.enter, .down)
        #expect(table.selectedRowIndexes == [1])
        try press(.enter, .escape, .down)
        #expect(table.selectedRowIndexes == [2])
        #expect(records.detail?.name == "Gamma")
        window.close()
    }

    /// Two people can't be renamed at once.
    @Test func returnWithSeveralSelectedEditsOne() async throws {
        let table = try await table(selecting: "Alpha")
        table.selectRowIndexes([0, 1], byExtendingSelection: false)
        try press(.enter)
        #expect(table.selectedRowIndexes.count == 1)
        #expect(records.selection.count == 1)
        try type("Changed")
        try press(.enter)
        #expect(try vault.records.rows(RecordQuery()).filter { $0.name == "Changed" }.count == 1)
        #expect(try saved("Gamma") != nil)
        window.close()
    }

    // MARK: Clicks

    @Test func doubleClickEditsThatCell() async throws {
        let table = try await table()
        try doubleClick(table, row: 2, column: "email")
        #expect(editor?.string == "")
        try type("g@example.org")
        // Clicking another row saves too.
        window.makeFirstResponder(table)
        #expect(try saved("Gamma")?.email == "g@example.org")
        window.close()
    }

    @Test func clickingAnotherFieldSavesAndLeavesTheCursorThere() async throws {
        _ = try await table(selecting: "Beta")
        func find(_ view: NSView?) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { field } else { view?.subviews.lazy.compactMap(find).first }
        }
        let other = try #require(find(window.contentView))
        try press(.enter)
        try type("Bravo")
        window.makeFirstResponder(other)
        #expect(try saved("Bravo") != nil)
        #expect(other.currentEditor() != nil)
        #expect(window.firstResponder === other.currentEditor())
        window.close()
    }

    // MARK: Changes while typing

    @Test func editingTheSortedColumnKeepsTheEditorOnTheSameRecord() async throws {
        let table = try await table(selecting: "Alpha")
        try press(.enter)
        try type("Zeta")
        try press(.tab)
        #expect(try await eventually { records.rows.map(\.name) == ["Beta", "Gamma", "Zeta"] })
        try await Task.sleep(for: .milliseconds(100))
        // The row hasn't moved, because it's still being edited.
        #expect(text(table, row: 0, column: "name") == "Zeta")
        try type("they/them")
        try press(.enter)
        #expect(try saved("Zeta")?.pronouns == "they/them")
        #expect(try await eventually { text(table, row: 2, column: "name") == "Zeta" && table.selectedRowIndexes == [2] })
        #expect(text(table, row: 2, column: "pronouns") == "they/them")
        #expect(text(table, row: 0, column: "name") == "Beta")
        window.close()
    }

    @Test func aRefreshDuringEditingKeepsTheText() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter)
        try type("Brav")
        _ = try vault.records.create(.person, name: "Aardvark")
        #expect(try await eventually { records.rows.count == 4 })
        try await Task.sleep(for: .milliseconds(100))
        #expect(table.numberOfRows == 3)
        try type("o")
        #expect(editor?.string == "Bravo")
        try press(.enter)
        #expect(try await eventually { table.numberOfRows == 4 && text(table, row: 2, column: "name") == "Bravo" })
        #expect(table.selectedRowIndexes == [2])

        // Cancelling catches up as well.
        try press(.enter)
        _ = try vault.records.create(.person, name: "Abacus")
        #expect(try await eventually { records.rows.count == 5 })
        try press(.escape)
        #expect(try await eventually { table.numberOfRows == 5 && table.selectedRowIndexes == [3] })
        window.close()
    }

    /// If the row moves out of sight, the table follows it.
    @Test func anEditedRowStaysInSight() async throws {
        for number in 10..<70 { _ = try vault.records.create(.person, name: "Sample \(number)") }
        #expect(try await eventually { records.rows.count == 63 })
        let table = try await table(selecting: "Alpha")
        try press(.enter)
        try type("Zeta")
        try press(.enter)
        #expect(try await eventually { table.selectedRowIndexes == [62] && table.rows(in: table.visibleRect).contains(62) })
        window.close()
    }

    @Test func changingListsWhileEditingSavesTheCell() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter)
        try type("Bravo")
        records.section = .kind(.org)
        #expect(try saved("Bravo") != nil)
        #expect(try await eventually { table.numberOfRows == 0 && editor == nil })
        window.close()
    }

    @Test func aBlankNameKeepsTheOldOne() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter)
        try type("  ")
        try press(.enter)
        #expect(text(table, row: 1, column: "name") == "Beta")
        #expect(try saved("Beta") != nil)
        window.close()
    }

    // MARK: New records

    @Test func aNewRecordStartsWithItsNameSelected() async throws {
        let table = try await table(selecting: "Beta")
        records.newRecord()
        #expect(try await eventually { editor?.string == "New Person" })
        #expect(editor?.selectedRange().length == 10)
        try type("Delta")
        try press(.enter)
        #expect(try await eventually { records.rows.map(\.name) == ["Alpha", "Beta", "Delta", "Gamma"] && table.selectedRowIndexes == [2] })
        window.close()
    }

    @Test func escapeOnANewUntouchedRecordRemovesIt() async throws {
        let table = try await table()
        records.newRecord()
        #expect(try await eventually { editor?.string == "New Person" })
        try type("Half a na")
        try press(.escape)
        #expect(try await eventually { table.numberOfRows == 3 })
        #expect(try saved("New Person") == nil)
        #expect(records.selection.isEmpty)
        #expect(window.firstResponder === table)

        // Once it's been named, Esc only cancels.
        records.newRecord()
        #expect(try await eventually { editor?.string == "New Person" })
        try press(.enter, .enter, .escape)
        #expect(try saved("New Person") != nil)
        window.close()
    }

    // MARK: Undo and locking

    @Test func aCellEditCanBeUndone() async throws {
        let table = try await table(selecting: "Beta")
        try press(.enter)
        try type("Bravo")
        try press(.enter)
        let undo = try #require(window.undoManager)
        #expect(undo.undoMenuItemTitle == "Undo Name Change")
        undo.undo()
        #expect(try saved("Beta") != nil)
        #expect(try await eventually { text(table, row: 1, column: "name") == "Beta" })
        // The typing itself isn't a second step.
        #expect(!undo.canUndo)
        #expect(undo.canRedo)
        window.close()
    }

    /// macOS doesn't say when undo changes the text, so without help this would save what isn't showing anymore.
    @Test func undoneTypingInACellIsNotSaved() async throws {
        _ = try await table(selecting: "Beta")
        try press(.enter)
        try type("Bravo")
        editor?.undoManager?.undo()
        #expect(editor?.string == "Beta")
        #expect(records.text(of: .name) == "Beta")
        try press(.enter)
        #expect(try saved("Beta") != nil)
        window.close()
    }

    @Test func lockingWhileEditingACellSavesIt() async throws {
        _ = try await table(selecting: "Beta")
        try press(.enter)
        try type("Bravo")
        let undo = try #require(window.undoManager)
        records.close()
        #expect(try vault.reopened().rows(RecordQuery()).map(\.name) == ["Alpha", "Bravo", "Gamma"])
        window.contentViewController = NSViewController()
        #expect(!undo.canUndo && !undo.canRedo)
        window.close()
    }

    /// These send text to other parts of macOS, which can keep it or send it off the Mac.
    @Test func macOSDoesNotReadWhatIsTyped() async throws {
        _ = try await table(selecting: "Beta")
        try press(.enter)
        let editor = try #require(editor)
        #expect(!editor.isAutomaticSpellingCorrectionEnabled)
        #expect(!editor.isContinuousSpellCheckingEnabled)
        #expect(!editor.isGrammarCheckingEnabled)
        #expect(!editor.isAutomaticDataDetectionEnabled)
        #expect(!editor.isAutomaticTextReplacementEnabled)
        #expect(!editor.isAutomaticTextCompletionEnabled)
        #expect(editor.inlinePredictionType == .no)
        #expect(editor.writingToolsBehavior == .none)
        window.close()
    }
}
