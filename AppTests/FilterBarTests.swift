import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

@MainActor
struct FilterBarTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: NSWindow

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    init() async throws {
        vault = try TestVault()
        for name in ["Alpha", "Beta"] { _ = try vault.records.create(.person, name: name) }
        records = RecordsModel(database: vault.database)
        window = KeyWindow(contentViewController: NSHostingController(rootView: RecordListView(records: records).frame(width: 900, height: 400)))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        let records = records
        #expect(try await eventually { records.rows.count == 2 })
    }

    private func searchField() throws -> NSTextField {
        func find(_ view: NSView?) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { field } else { view?.subviews.lazy.compactMap(find).first }
        }
        return try #require(find(window.contentView))
    }

    @Test func findingTypingAndEsc() async throws {
        let field = try searchField()
        #expect(field.currentEditor() == nil)
        records.searchRequests += 1
        #expect(try await eventually { field.currentEditor() != nil })
        let editor = try #require(field.currentEditor() as? NSTextView)
        for character in "bet" { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
        #expect(records.searchText == "bet")
        #expect(try await eventually { records.rows.map(\.name) == ["Beta"] })
        editor.doCommand(by: #selector(NSResponder.cancelOperation))
        #expect(try await eventually { records.searchText == "" && records.rows.count == 2 })
        window.close()
    }

    /// What Drew searches for can be as private as a record.
    @Test func theSearchFieldKeepsTypingInsideRoster() async throws {
        records.searchRequests += 1
        let field = try searchField()
        #expect(try await eventually { field.currentEditor() != nil })
        let editor = try #require(field.currentEditor() as? NSTextView)
        #expect(!editor.isAutomaticSpellingCorrectionEnabled)
        #expect(!editor.isContinuousSpellCheckingEnabled)
        #expect(editor.writingToolsBehavior == .none)
        window.close()
    }
}
