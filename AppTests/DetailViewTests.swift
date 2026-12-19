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

    // MARK: Undoing a change to a record that isn't open

    /// Two records with notes, with the second one open and everything sharing the window's undo history.
    private func openOther() async throws -> (other: Record, undo: UndoManager) {
        let undo = try #require(window.undoManager)
        undo.groupsByEvent = false
        records.undoManager = undo
        try vault.records.setNotes("Notes of Sample", for: record.id)
        let other = try vault.records.create(.person, name: "Other")
        try vault.records.setNotes("Notes of Other", for: other.id)
        #expect(try await eventually { records.rows.count == 2 })
        return (other, undo)
    }

    private func show(_ record: Record) async throws -> NSTextView {
        records.selection = [record.id]
        let notes = try vault.records.record(id: record.id)?.notes
        #expect(try await eventually { views(NSTextView.self).contains { !$0.isFieldEditor && $0.string == notes } })
        return try #require(views(NSTextView.self).first { !$0.isFieldEditor && $0.string == notes })
    }

    /// Long enough for notes to save themselves.
    private func savedNotes(_ record: Record) async throws -> String? {
        try await Task.sleep(for: .milliseconds(800))
        records.saveDrafts()
        return try vault.records.record(id: record.id)?.notes
    }

    @Test(arguments: ["Notes of Other", ""])
    func undoingAChangeToAnotherRecordLeavesBothNotesAlone(notes: String) async throws {
        let (other, undo) = try await openOther()
        try vault.records.setNotes(notes, for: other.id)
        records.edit(.phone, to: "555-0100", for: [record.id])
        _ = try await show(other)
        undo.undo()
        #expect(records.selection == [record.id])
        #expect(try await savedNotes(record) == "Notes of Sample")
        #expect(try await savedNotes(other) == notes)
        #expect(try vault.records.record(id: record.id)?.phone == nil)
        undo.redo()
        #expect(try await savedNotes(record) == "Notes of Sample")
        #expect(try vault.records.record(id: record.id)?.phone == "555-0100")
        window.close()
    }

    @Test func undoingNotesFromAnotherRecordPutsThemBackWhereTheyWere() async throws {
        let (other, undo) = try await openOther()
        let notes = try await show(record)
        window.makeFirstResponder(notes)
        notes.selectAll(nil)
        undo.beginUndoGrouping()
        type("Typed", into: notes)
        undo.endUndoGrouping()
        _ = try await show(other)
        #expect(try vault.records.record(id: record.id)?.notes == "Typed")
        undo.undo()
        #expect(try await savedNotes(record) == "Notes of Sample")
        #expect(try await savedNotes(other) == "Notes of Other")
        window.close()
    }

    @Test func undoingNotesAfterComingBackToTheRecordSticks() async throws {
        let (other, undo) = try await openOther()
        let notes = try await show(record)
        window.makeFirstResponder(notes)
        notes.selectAll(nil)
        undo.beginUndoGrouping()
        type("Typed", into: notes)
        undo.endUndoGrouping()
        _ = try await show(other)
        _ = try await show(record)
        undo.undo()
        #expect(try await savedNotes(record) == "Notes of Sample")
        #expect(try await savedNotes(other) == "Notes of Other")
        window.close()
    }

    @Test func undoingAnArchiveLeavesNotesAlone() async throws {
        let (other, undo) = try await openOther()
        records.query.scope = .includingArchived
        #expect(try await eventually { records.rows.count == 2 })
        _ = try await show(record)
        records.archiveTargets()
        _ = try await show(other)
        undo.undo()
        #expect(try await savedNotes(record) == "Notes of Sample")
        #expect(try await savedNotes(other) == "Notes of Other")
        #expect(try vault.records.record(id: record.id)?.archivedAt == nil)
        window.close()
    }

    /// These send text to other parts of macOS, which can keep it or send it off the Mac.
    @Test func macOSDoesNotReadWhatIsTyped() async throws {
        let notes = try await notesView()
        let field = try #require(textFields().first)
        window.makeFirstResponder(field)
        let editor = try #require(window.fieldEditor(false, for: field) as? NSTextView)
        for view in [notes, editor] {
            window.makeFirstResponder(view === notes ? notes : field)
            // macOS does this after every event, like the click or Tab that brings Drew here.
            NSApp.updateWindows()
            #expect(view.inlinePredictionType == .no)
            #expect(!view.isAutomaticTextReplacementEnabled)
            #expect(!view.isAutomaticTextCompletionEnabled)
            #expect(!view.isGrammarCheckingEnabled)
            #expect(!view.isAutomaticLinkDetectionEnabled)
            #expect(!view.isAutomaticSpellingCorrectionEnabled)
            #expect(!view.isContinuousSpellCheckingEnabled)
            #expect(!view.isAutomaticDataDetectionEnabled)
            #expect(view.writingToolsBehavior == .none)
        }
        window.close()
    }
}
