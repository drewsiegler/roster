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
    /// Shows and says that the record is archived, because being a bit grayer is easy to miss.
    var isMarkedArchived = false {
        didSet { if isMarkedArchived != oldValue { showMark() } }
    }
    /// Only made for rows that need one.
    private var mark: NSImageView?
    private var textEnd: NSLayoutConstraint?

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
        let end = text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)
        textEnd = end
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            end,
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func showMark() {
        if mark == nil, isMarkedArchived {
            let new = NSImageView(image: NSImage(systemSymbolName: "archivebox", accessibilityDescription: "Archived") ?? NSImage())
            new.setAccessibilityLabel("Archived")
            new.contentTintColor = .secondaryLabelColor
            new.symbolConfiguration = .init(scale: .small)
            new.translatesAutoresizingMaskIntoConstraints = false
            addSubview(new)
            NSLayoutConstraint.activate([
                new.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                new.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            mark = new
        }
        mark?.isHidden = !isMarkedArchived
        textEnd?.constant = isMarkedArchived ? -22 : -2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }
}
