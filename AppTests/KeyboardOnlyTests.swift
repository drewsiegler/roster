import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// M2's acceptance test: a record of every kind is made, edited and archived without touching the mouse.
/// `MenuTests` checks that ⌘1 to ⌘6, ⌘N and ⌘⌫ are on the menu items that do what this calls.
@MainActor
struct KeyboardOnlyTests {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    @Test(arguments: RecordKind.allCases)
    func makesEditsAndArchives(_ kind: RecordKind) async throws {
        let vault = try TestVault()
        let records = RecordsModel(database: vault.database)
        let window = KeyWindow(contentViewController: NSHostingController(
            rootView: RecordListView(records: records).frame(width: 900, height: 400)))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        var editor: NSTextView? { (window.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0 : nil } }
        func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code))
        }
        func type(_ text: String) throws {
            try #require(editor).insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        // ⌘1 to ⌘6, then ⌘N, the name and Return.
        records.section = .kind(kind)
        records.newRecord()
        #expect(try await eventually { editor != nil })
        try type("First name")
        window.sendEvent(try key("\r", 36))
        #expect(try await eventually { records.rows.map(\.name) == ["First name"] })
        #expect(try await eventually { window.firstResponder is RecordTableView })

        // Return to edit, Return to save.
        window.sendEvent(try key("\r", 36))
        #expect(try await eventually { editor != nil })
        editor?.selectAll(nil)
        try type("Second name")
        window.sendEvent(try key("\r", 36))
        #expect(try await eventually { records.rows.map(\.name) == ["Second name"] })
        #expect(try await eventually { window.firstResponder is RecordTableView })

        // ⌘⌫ from the table.
        RosterCommands.archive(records, event: try key("\u{7F}", 51, .command), responder: window.firstResponder)
        #expect(try await eventually { records.rows.isEmpty })
        records.section = .archive
        #expect(try await eventually { records.rows.map(\.name) == ["Second name"] })
        #expect(records.rows.first?.kind == kind)
    }
}
