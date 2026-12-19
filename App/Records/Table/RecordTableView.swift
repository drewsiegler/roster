import AppKit

/// The table itself. It adds Return, and it knows which window's undo history to use.
final class RecordTableView: NSTableView {
    var onReturn: () -> Void = {}
    var onWindow: (NSWindow?) -> Void = { _ in }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // Return, and Enter on a number pad.
        if modifiers.isEmpty, event.keyCode == 36 || event.keyCode == 76 {
            onReturn()
        } else {
            super.keyDown(with: event)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindow(window)
    }
}

/// One cell. It's only a label until the controller edits it, so a single click never starts typing.
final class RecordCellView: NSTableCellView {
    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let text = NSTextField(labelWithString: "")
        let cell = QuietTextFieldCell(textCell: "")
        cell.usesSingleLineMode = true
        cell.lineBreakMode = .byTruncatingTail
        cell.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.cell = cell
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }
}

/// Keeps macOS from sending what's typed to its other parts, or keeping it in files outside Roster.
private final class QuietTextFieldCell: NSTextFieldCell {
    override func setUpFieldEditorAttributes(_ text: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(text)
        guard let editor = text as? NSTextView else { return text }
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.inlinePredictionType = .no
        editor.writingToolsBehavior = .none
        return text
    }
}
