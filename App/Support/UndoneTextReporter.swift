import AppKit

/// Tells text fields when undo or redo has changed their text.
///
/// On macOS 27.4 nothing else does, for any text view that uses TextKit 2, and that includes all of SwiftUI's. Without
/// this, the screen would show the undone text while Roster kept the old text and saved it.
@MainActor
final class UndoneTextReporter: NSObject {
    /// The text views that share the undo history in use, with what they said before it started.
    private var before: [(view: NSTextView, text: String)] = []

    override init() {
        super.init()
        DeletionUndo.keepSeparate
        for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(textMayChange), name: name, object: nil)
        }
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(textMayHaveChanged), name: name, object: nil)
        }
    }

    @objc private func textMayChange(_ notification: Notification) {
        guard let undoManager = notification.object as? UndoManager else { return }
        before = NSApp.windows.flatMap { Self.textViews(in: $0.contentView) }
            .filter { $0.undoManager === undoManager }
            .map { ($0, $0.string) }
    }

    /// Only text that undo changed gets reported. Undoing a change to a record can open that record, and a view that's
    /// about to go would report the text of the one before it.
    @objc private func textMayHaveChanged(_ notification: Notification) {
        let changed = before.filter { $0.view.string != $0.text }
        before = []
        for (view, _) in changed { view.didChangeText() }
    }

    /// Includes the one that's typing in a text field.
    private static func textViews(in view: NSView?) -> [NSTextView] {
        guard let view else { return [] }
        return ((view as? NSTextView).map { [$0] } ?? []) + view.subviews.flatMap { textViews(in: $0) }
    }
}
