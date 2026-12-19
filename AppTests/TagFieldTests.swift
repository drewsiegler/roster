import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Types in the real tag field, in the detail column and over the table.
@MainActor
struct TagFieldTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let record: Record

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    init() throws {
        vault = try TestVault()
        record = try vault.records.create(.person, name: "Sample")
        let other = try vault.records.create(.person, name: "Tagged")
        let tags = TagRepository(vault.database)
        try tags.add(["Housing"], to: [record.id])
        try tags.add(["Transit", "Youth"], to: [other.id])
        records = RecordsModel(database: vault.database)
    }

    private func open(_ view: some View) -> NSWindow {
        let window = KeyWindow(contentViewController: NSHostingController(rootView: view.frame(width: 500, height: 600)))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func find<View: NSView>(_ type: View.Type, in view: NSView?) -> View? {
        view as? View ?? view?.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    private func saved() throws -> [String]? { try vault.records.record(id: record.id)?.tags.map(\.name) }
    private func shown(_ field: NSTokenField) -> [String]? { field.objectValue as? [String] }

    /// Goes to the field, like pressing Tab. The cursor has to end up after the last tag.
    private func edit(_ field: NSTokenField) throws -> NSTextView {
        field.window?.makeFirstResponder(field)
        return try #require(field.currentEditor() as? NSTextView)
    }

    private func type(_ text: String, into editor: NSTextView) {
        for character in text { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
    }

    private func detailField() async throws -> NSTokenField {
        let window = open(DetailView(records: records))
        #expect(try await eventually { records.rows.count == 2 && records.tags.count == 3 })
        records.selection = [record.id]
        #expect(try await eventually { find(NSTokenField.self, in: window.contentView) != nil })
        return try #require(find(NSTokenField.self, in: window.contentView))
    }

    @Test func tagsTypedInTheDetailColumnAreSaved() async throws {
        let field = try await detailField()
        #expect(shown(field) == ["Housing"])
        let editor = try edit(field)
        // An existing tag keeps its own capitals, and the last one isn't finished.
        type("youth,Parks", into: editor)
        #expect(records.text(of: .tags) == "Housing, Youth, Parks")
        #expect(try saved() == ["Housing"])
        field.window?.makeFirstResponder(nil)
        #expect(try await eventually { try saved() == ["Housing", "Parks", "Youth"] })
        #expect(try await eventually { shown(field) == ["Housing", "Parks", "Youth"] })
        field.window?.close()
    }

    @Test func deletingBackRemovesATag() async throws {
        let field = try await detailField()
        try edit(field).doCommand(by: #selector(NSResponder.deleteBackward))
        #expect(records.text(of: .tags) == "")
        field.window?.makeFirstResponder(nil)
        #expect(try await eventually { try saved() == [] })
        field.window?.close()
    }

    @Test func escKeepsTheOldTags() async throws {
        let field = try await detailField()
        let editor = try edit(field)
        type("Parks,", into: editor)
        editor.doCommand(by: #selector(NSResponder.cancelOperation))
        #expect(field.currentEditor() == nil)
        #expect(records.text(of: .tags) == "Housing")
        #expect(try await eventually { shown(field) == ["Housing"] })
        records.saveDrafts()
        #expect(try saved() == ["Housing"])
        field.window?.close()
    }

    @Test func suggestionsLeaveOutTagsItHas() async throws {
        let field = try await detailField()
        let suggest = { (text: String) in
            field.delegate?.tokenField?(field, completionsForSubstring: text, indexOfToken: 0, indexOfSelectedItem: nil) as? [String]
        }
        #expect(suggest("t") == ["Transit"])
        #expect(suggest("YO") == ["Youth"])
        #expect(suggest("h") == [])
        field.window?.close()
    }

    /// The suggestions are in a window of their own, and they're names from Roster.
    @Test func suggestionsAreHiddenFromScreenSharing() async throws {
        let protection = ScreenShareProtection(isOn: true)
        let field = try await detailField()
        type("tr", into: try edit(field))
        let lists = { NSApp.windows.filter { $0.isVisible && $0.className.contains("Completion") } }
        #expect(try await eventually { !lists().isEmpty })
        NotificationCenter.default.post(name: NSApplication.didUpdateNotification, object: NSApp)
        #expect(lists().allSatisfy { $0.sharingType == .none })
        field.window?.close()
        protection.isOn = false
    }

    @Test func theTagFieldKeepsTypingInsideRoster() async throws {
        let editor = try edit(try await detailField())
        #expect(!editor.isAutomaticSpellingCorrectionEnabled)
        #expect(!editor.isContinuousSpellCheckingEnabled)
        #expect(!editor.isAutomaticTextReplacementEnabled)
        #expect(editor.inlinePredictionType == .no)
        #expect(editor.writingToolsBehavior == .none)
        editor.window?.close()
    }

    @Test func undoneTypingInTheTagFieldIsNotSaved() async throws {
        let field = try await detailField()
        let editor = try edit(field)
        type("Parks", into: editor)
        #expect(records.text(of: .tags) == "Housing, Parks")
        editor.undoManager?.undo()
        #expect(records.text(of: .tags) == "Housing")
        field.window?.close()
    }

    // MARK: The tags cell

    @Test func doubleClickingTheTagsCellEditsThem() async throws {
        let window = open(RecordTable(records: records))
        #expect(try await eventually { find(RecordTableView.self, in: window.contentView)?.numberOfRows == 2 })
        let table = try #require(find(RecordTableView.self, in: window.contentView))
        let controller = try #require(table.delegate as? RecordTableController)
        controller.open(row: 0, column: table.column(withIdentifier: .init("tags")))
        #expect(records.selection == [record.id])
        let popover = try #require(controller.popover)
        let content = popover.contentViewController?.view
        #expect(try await eventually { find(NSTokenField.self, in: content)?.currentEditor() != nil })
        let field = try #require(find(NSTokenField.self, in: content))
        #expect(shown(field) == ["Housing"])
        let editor = try #require(field.currentEditor() as? NSTextView)
        type("Parks", into: editor)
        // The first Return finishes the tag, and the second one closes the popover.
        editor.doCommand(by: #selector(NSResponder.insertNewline))
        #expect(controller.popover?.isShown == true)
        #expect(try saved() == ["Housing"])
        field.currentEditor()?.doCommand(by: #selector(NSResponder.insertNewline))
        #expect(try saved() == ["Housing", "Parks"])
        #expect(try await eventually { controller.popover == nil })
        window.close()
    }
}
