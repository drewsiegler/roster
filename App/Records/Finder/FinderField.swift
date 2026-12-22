import AppKit
import SwiftUI

/// A text field above or below a list. The cursor stays here while the arrow keys move through the list.
struct FinderField: NSViewRepresentable {
    struct Keys {
        /// -1 for up and 1 for down.
        var onMove: (Int) -> Void
        var onReturn: () -> Void
        var onOptionReturn: () -> Void = {}
        var onCancel: () -> Void
        /// Delete, with nothing typed.
        var onDelete: () -> Void = {}
    }

    @Binding var text: String
    let name: String
    let prompt: String
    var fontSize = NSFont.systemFontSize
    /// True to take the cursor as soon as the field shows.
    var startsFocused = true
    let keys: Keys

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = StartingTextField()
        field.startsFocused = startsFocused
        let cell = QuietTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isBezeled = true
        cell.bezelStyle = .roundedBezel
        cell.drawsBackground = true
        cell.isScrollable = true
        cell.lineBreakMode = .byClipping
        cell.font = .systemFont(ofSize: fontSize)
        cell.placeholderString = prompt
        field.cell = cell
        field.delegate = context.coordinator
        // VoiceOver asks the cell.
        cell.setAccessibilityLabel(name)
        field.stringValue = text
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: FinderField

        init(_ parent: FinderField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp): parent.keys.onMove(-1)
            case #selector(NSResponder.moveDown): parent.keys.onMove(1)
            case #selector(NSResponder.insertNewline): parent.keys.onReturn()
            case #selector(NSResponder.insertNewlineIgnoringFieldEditor): parent.keys.onOptionReturn()
            case #selector(NSResponder.cancelOperation): parent.keys.onCancel()
            case #selector(NSResponder.deleteBackward) where textView.string.isEmpty: parent.keys.onDelete()
            default: return false
            }
            return true
        }
    }
}

/// Takes the cursor as soon as it's in a window, with what's already typed selected.
private final class StartingTextField: NSTextField {
    var startsFocused = true

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard startsFocused else { return }
        // Not yet, because the window is still being put together.
        Task { [weak self] in
            if let self, let window { window.makeFirstResponder(self) }
        }
    }
}
