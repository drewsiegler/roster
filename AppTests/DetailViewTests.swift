import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Types into the real views, the way Drew would.
@MainActor
struct DetailViewTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: NSWindow
    private let record: Record

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    init() async throws {
        vault = try TestVault()
        record = try vault.records.create(.person, name: "Sample")
        records = RecordsModel(database: vault.database)
        window = KeyWindow(contentViewController: NSHostingController(
            rootView: DetailView(records: records).frame(width: 340, height: 900)))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
    }

    private func views<View: NSView>(_ type: View.Type, in view: NSView? = nil) -> [View] {
        guard let view = view ?? window.contentView else { return [] }
        return (view as? View).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }

    /// Without the tags, which have tests of their own.
    private func textFields() -> [NSTextField] {
        views(NSTextField.self).filter { $0.isEditable && !($0 is NSTokenField) }
    }

    private func notesView() async throws -> NSTextView {
        records.selection = [record.id]
        #expect(try await eventually { views(NSTextView.self).contains { !$0.isFieldEditor } })
        return try #require(views(NSTextView.self).first { !$0.isFieldEditor })
    }

    private func type(_ text: String, into view: NSTextView) {
        for character in text { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    @Test func typingInTheNotesSavesThem() async throws {
        let notes = try await notesView()
        window.makeFirstResponder(notes)
        type("Hello there", into: notes)
        #expect(try await eventually { try vault.records.record(id: record.id)?.notes == "Hello there" })
        type(" again", into: notes)
        #expect(notes.string == "Hello there again")
        records.close()
        #expect(try vault.reopened().record(id: record.id)?.notes == "Hello there again")
        window.close()
    }

    @Test func leavingAFieldSavesIt() async throws {
        let notes = try await notesView()
        let fields = textFields()
        // Name, pronouns, email, phone, website, address and sort name.
        #expect(fields.count == 7)
        window.makeFirstResponder(fields[3])
        type("555-0100", into: try #require(window.fieldEditor(false, for: fields[3]) as? NSTextView))
        #expect(try vault.records.record(id: record.id)?.phone == nil)
        window.makeFirstResponder(notes)
        #expect(try await eventually { try vault.records.record(id: record.id)?.phone == "555-0100" })
        window.close()
    }

    /// macOS doesn't say when undo changes the text, so without help the screen and the database would disagree.
    @Test func undoneTypingInTheNotesIsSavedToo() async throws {
        let notes = try await notesView()
        window.makeFirstResponder(notes)
        type("Hello there", into: notes)
        #expect(try await eventually { try vault.records.record(id: record.id)?.notes == "Hello there" })
        let undo = try #require(notes.undoManager)
        // It has to work when the cursor is somewhere else by then.
        window.makeFirstResponder(nil)
        undo.undo()
        #expect(notes.string == "")
        #expect(records.notes == "")
        #expect(try await eventually { try vault.records.record(id: record.id)?.notes == "" })
        undo.redo()
        #expect(records.notes == "Hello there")
        window.close()
    }

    @Test func undoneTypingInAFieldIsNotSaved() async throws {
        _ = try await notesView()
        let field = textFields()[3]
        window.makeFirstResponder(field)
        let editor = try #require(window.fieldEditor(false, for: field) as? NSTextView)
        type("555-0100", into: editor)
        #expect(records.text(of: .phone) == "555-0100")
        editor.undoManager?.undo()
        #expect(editor.string == "")
        #expect(records.text(of: .phone) == "")
        window.makeFirstResponder(nil)
        records.close()
        #expect(try vault.reopened().record(id: record.id)?.phone == nil)
        window.close()
    }

    /// These send text to other parts of macOS, which can keep it or send it off the Mac.
    @Test func macOSDoesNotReadWhatIsTyped() async throws {
        let notes = try await notesView()
        let field = try #require(textFields().first)
        window.makeFirstResponder(field)
        let editor = try #require(window.fieldEditor(false, for: field) as? NSTextView)
        for view in [notes, editor] {
            #expect(!view.isAutomaticSpellingCorrectionEnabled)
            #expect(!view.isContinuousSpellCheckingEnabled)
            #expect(!view.isAutomaticDataDetectionEnabled)
            #expect(view.writingToolsBehavior == .none)
        }
        window.close()
    }
}
