import AppKit
import RosterKit
import SwiftUI

/// Tags as tokens, with suggestions while typing. A comma or Return finishes a tag.
struct TagField: NSViewRepresentable {
    /// Names separated by commas, with whatever is being typed at the end.
    @Binding var text: String
    /// Every tag there is.
    let suggestions: [String]
    /// No border, for the detail column.
    var isPlain = false
    var startsEditing = false
    /// Leaving the field, or Return when there's no tag left to finish.
    let onSave: () -> Void
    /// Return when there's nothing left to finish.
    var onReturn: () -> Void = {}
    /// Esc. The text should go back to what it was.
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTokenField {
        let field = StartingTokenField()
        field.startsEditing = startsEditing
        let cell = QuietTokenFieldCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isBezeled = !isPlain
        cell.drawsBackground = !isPlain
        cell.wraps = true
        cell.font = .systemFont(ofSize: NSFont.systemFontSize)
        cell.placeholderString = "Add tags"
        field.cell = cell
        field.delegate = context.coordinator
        // VoiceOver asks the cell.
        cell.setAccessibilityLabel("Tags")
        field.objectValue = Tag.names(in: text)
        return field
    }

    func updateNSView(_ field: NSTokenField, context: Context) {
        context.coordinator.parent = self
        let names = Tag.names(in: text)
        if names != context.coordinator.names(in: field) { field.objectValue = names }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTokenField, context: Context) -> CGSize? {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 240, height: 0)).width
        guard width > 0, width < .infinity, let cell = field.cell else { return nil }
        return CGSize(width: width, height: cell.cellSize(forBounds: CGRect(x: 0, y: 0, width: width, height: 1000)).height)
    }

    @MainActor
    final class Coordinator: NSObject, NSTokenFieldDelegate {
        var parent: TagField

        init(_ parent: TagField) { self.parent = parent }

        /// Includes what's being typed.
        func names(in field: NSTokenField) -> [String] {
            Tag.names(in: (field.objectValue as? [String] ?? []).joined(separator: ","))
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTokenField else { return }
            parent.text = names(in: field).joined(separator: ", ")
        }

        func controlTextDidEndEditing(_ notification: Notification) { parent.onSave() }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline):
                // Each finished tag is an attachment. Return finishes the one being typed first.
                let typing = textView.string.trimmingCharacters(in: .whitespaces.union(["\u{FFFC}"]))
                guard typing.isEmpty else { return false }
                control.window?.makeFirstResponder(nil)
                parent.onReturn()
            case #selector(NSResponder.cancelOperation):
                control.abortEditing()
                parent.onCancel()
                control.window?.makeFirstResponder(nil)
            default:
                return false
            }
            return true
        }

        func tokenField(
            _ field: NSTokenField, completionsForSubstring text: String, indexOfToken index: Int,
            indexOfSelectedItem selected: UnsafeMutablePointer<Int>?
        ) -> [Any]? {
            // Nothing is chosen until Drew picks it, so "hou" stays "hou".
            selected?.pointee = -1
            let used = Set(names(in: field).map { $0.localizedLowercase })
            return parent.suggestions.filter {
                $0.range(of: text, options: [.caseInsensitive, .diacriticInsensitive, .anchored], locale: .current) != nil
                    && ($0.localizedLowercase == text.localizedLowercase || !used.contains($0.localizedLowercase))
            }
        }

        /// A tag that exists keeps its own capitals, and nothing goes in twice.
        func tokenField(_ field: NSTokenField, shouldAdd tokens: [Any], at index: Int) -> [Any] {
            let all = (field.objectValue as? [String] ?? []).map(\.localizedLowercase)
            return Tag.names(in: tokens.compactMap { $0 as? String }.joined(separator: ",")).compactMap { name in
                guard all.count(where: { $0 == name.localizedLowercase }) < 2 else { return nil }
                return parent.suggestions.first { $0.localizedCaseInsensitiveCompare(name) == .orderedSame } ?? name
            }
        }
    }
}

private final class StartingTokenField: NSTokenField {
    /// Starts editing as soon as it's in a window.
    var startsEditing = false

    /// A text field starts with everything selected, and then typing would replace every tag.
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let editor = currentEditor() { editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0) }
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard startsEditing, window != nil else { return }
        startsEditing = false
        // Not yet, because the window is still being put together.
        Task { [weak self] in
            guard let self, let window else { return }
            // A popover may have started it already.
            if currentEditor() == nil { window.makeFirstResponder(self) }
        }
    }
}

/// Keeps what's typed inside Roster, like the table's cells.
private final class QuietTokenFieldCell: NSTokenFieldCell {
    /// For VoiceOver. Each tag says its own name, but the field as a whole would be a blank for each one.
    override func accessibilityValue() -> Any? { (objectValue as? [String])?.joined(separator: ", ") }

    override func setUpFieldEditorAttributes(_ text: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(text)
        (text as? NSTextView)?.keepTypingInsideRoster()
        return text
    }
}

/// The tags cell's popover.
struct TagEditor: View {
    let records: RecordsModel
    let record: Record
    let onDone: () -> Void

    var body: some View {
        TagField(
            text: Binding { records.text(of: .tags, in: record) } set: { records.type($0, in: .tags, of: record.id) },
            suggestions: records.tags.map(\.tag.name), startsEditing: true
        ) {
            records.saveDrafts()
        } onReturn: {
            onDone()
        } onCancel: {
            records.discardDraft(of: .tags, in: record.id)
            onDone()
        }
        .frame(width: 280)
        .padding(12)
    }
}
