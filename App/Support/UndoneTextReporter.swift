import AppKit

/// Tells text fields when undo or redo has changed their text.
///
/// On macOS 27.4 nothing else does, for any text view that uses TextKit 2, and that includes all of SwiftUI's. Without
/// this, the screen would show the undone text while Roster kept the old text and saved it.
@MainActor
final class UndoneTextReporter: NSObject {
    override init() {
        super.init()
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(textMayHaveChanged), name: name, object: nil)
        }
    }

    /// Undo doesn't say which text it changed, so this tells every text view that shares the history.
    @objc private func textMayHaveChanged(_ notification: Notification) {
        guard let undoManager = notification.object as? UndoManager else { return }
        for window in NSApp.windows {
            for view in Self.textViews(in: window.contentView) where view.undoManager === undoManager {
                view.didChangeText()
            }
        }
    }

    /// Includes the one that's typing in a text field.
    private static func textViews(in view: NSView?) -> [NSTextView] {
        guard let view else { return [] }
        return ((view as? NSTextView).map { [$0] } ?? []) + view.subviews.flatMap { textViews(in: $0) }
    }
}
