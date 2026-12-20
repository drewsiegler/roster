import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Anywhere Drew types, ⌘Z after deleting brings back what was deleted.
@MainActor
struct DeletionUndoTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    enum Place: CaseIterable { case recordNotes, recordName, logNotes, logSummary, logWith }

    /// The place with the cursor in it, and nothing typed yet.
    private func open(_ place: Place) async throws -> (window: TestWindow, text: NSTextView) {
        let window: TestWindow
        if [.recordNotes, .recordName].contains(place) {
            let id = try vault.records.create(.person, name: "Sample").id
            records.selection = [id]
            #expect(try await eventually { records.detail?.id == id })
            window = TestWindow(DetailView(records: records).frame(width: 340, height: 900))
        } else {
            records.askToLog()
            guard case .log(let logging) = records.sheet else { throw Missing() }
            window = TestWindow(LogView(records: records, logging: logging))
        }
        #expect(try await eventually { window.views(NSTextView.self).contains { !$0.isFieldEditor } })
        let target: NSView? = switch place {
        case .recordNotes, .logNotes: window.views(NSTextView.self).first { !$0.isFieldEditor }
        case .recordName, .logSummary: window.views(NSTextField.self).first { $0.isEditable }
        case .logWith: window.views(NSTextField.self).first { $0.accessibilityLabel() == "With" }
        }
        #expect(window.window.makeFirstResponder(try #require(target)))
        try await Task.sleep(for: .milliseconds(100))
        let text = try #require(window.window.firstResponder as? NSTextView)
        text.selectAll(nil)
        try window.pressKey(.delete)
        text.undoManager?.removeAllActions()
        return (window, text)
    }

    private struct Missing: Error {}

    @Test(arguments: Place.allCases) func undoBringsBackWhatWasDeleted(_ place: Place) async throws {
        let (window, text) = try await open(place)
        try window.typeKeys("first ")
        try window.typeKeys("second")
        #expect(text.string == "first second")
        // Pressed one at a time, but it's one thing to undo.
        for _ in 0..<6 { try window.pressKey(.delete) }
        #expect(text.string == "first ")
        text.undoManager?.undo()
        #expect(text.string == "first second")
        text.undoManager?.redo()
        #expect(text.string == "first ")
        text.undoManager?.undo()
        text.undoManager?.undo()
        #expect(text.string == "")
        window.close()
    }

    @Test func theLineThatWasKeptStays() async throws {
        let (window, text) = try await open(.recordNotes)
        try window.typeKeys("A line")
        try window.pressKey(.enter)
        try window.typeKeys("Another line")
        for _ in 0..<12 { try window.pressKey(.delete) }
        text.undoManager?.undo()
        #expect(text.string == "A line\nAnother line")
        // What's on the screen is what's kept.
        #expect(try await eventually { records.detail.map(records.notes) == "A line\nAnother line" })
        window.close()
    }

    @Test func typingOverAMistakeIsUndoneOnItsOwn() async throws {
        let (window, text) = try await open(.logNotes)
        try window.typeKeys("Meeting on Tue")
        for _ in 0..<3 { try window.pressKey(.delete) }
        try window.typeKeys("Wed")
        var steps: [String] = []
        while text.undoManager?.canUndo == true {
            text.undoManager?.undo()
            steps.append(text.string)
        }
        #expect(steps == ["Meeting on ", "Meeting on Tue", ""])
        window.close()
    }
}
