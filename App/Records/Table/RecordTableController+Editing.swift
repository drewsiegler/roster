import AppKit
import RosterKit

/// Typing in a text cell. What's typed goes to the model as a draft, so locking saves it like anything else.
extension RecordTableController: NSTextFieldDelegate {
    func editSelectedName() {
        guard table.selectedRow >= 0 else { return NSSound.beep() }
        edit(.name, row: table.selectedRow)
    }

    /// Starts naming the record that was just added, once its row is here.
    func nameNewRecord() {
        guard editing == nil, let id = records?.recordToName, table.window != nil,
              let row = content.rows.firstIndex(where: { $0.id == id }) else { return }
        records?.recordToName = nil
        edit(.name, row: row, isNewRecord: true)
    }

    func edit(_ field: RecordField, row: Int, isNewRecord: Bool = false) {
        let column = table.column(withIdentifier: .init(field.rawValue))
        guard column >= 0, content.rows.indices.contains(row), content.rows[row].hasTextCell(field) else { return }
        // Only one record is ever edited, however many were selected.
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        table.scrollColumnToVisible(column)
        guard let text = textField(row: row, field: field) else { return }
        editing = Editing(id: content.rows[row].id, row: row, field: field, isNewRecord: isNewRecord)
        text.isEditable = true
        text.delegate = self
        table.editColumn(column, row: row, with: nil, select: true)
        if text.currentEditor() == nil { stopEditing() }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let editing, let text = textField(row: editing.row, field: editing.field) else { return }
        records?.type(text.currentEditor()?.string ?? text.stringValue, in: editing.field, of: editing.id)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline): table.window?.makeFirstResponder(table)
        case #selector(NSResponder.insertTab): moveEditor(by: 1)
        case #selector(NSResponder.insertBacktab): moveEditor(by: -1)
        case #selector(NSResponder.cancelOperation): cancelEditing()
        default: return false
        }
        return true
    }

    /// Return, Tab and clicking somewhere else all end up here.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let editing else { return }
        if isClicking() { holdRows() }
        records?.saveDrafts()
        stopEditing()
        if let saved = records?.detail?.row, saved.id == editing.id, saved != content.rows[editing.row] {
            content.rows[editing.row] = saved
            // Whatever came in before the save is out of date, and newer rows are on their way.
            pending = nil
        }
        redraw(editing.row)
        // Tab starts editing the next cell before the rows can move.
        if !isMovingEditor { showPending() }
    }

    private func moveEditor(by step: Int) {
        guard let editing else { return }
        let fields = table.tableColumns.filter { !$0.isHidden }.compactMap(field).filter(content.rows[editing.row].hasTextCell)
        guard let index = fields.firstIndex(of: editing.field) else { return }
        isMovingEditor = true
        table.window?.makeFirstResponder(table)
        edit(fields[(index + step + fields.count) % fields.count], row: editing.row)
        isMovingEditor = false
        if self.editing == nil { showPending() }
    }

    private func cancelEditing() {
        guard let editing else { return }
        records?.discardDraft(of: editing.field, in: editing.id)
        stopEditing()
        redraw(editing.row)
        showPending()
        if editing.isNewRecord { records?.removeNewRecord() }
    }

    /// Saves and closes the open cell.
    func finishEditing() {
        if editing != nil { table.window?.makeFirstResponder(table) }
    }

    /// Closes the editor without saving.
    func stopEditing() {
        guard let editing else { return }
        self.editing = nil
        guard let text = textField(row: editing.row, field: editing.field) else { return }
        if text.currentEditor() != nil {
            text.abortEditing()
            table.window?.makeFirstResponder(table)
        }
        text.isEditable = false
        text.delegate = nil
    }

    private func textField(row: Int, field: RecordField) -> NSTextField? {
        let column = table.column(withIdentifier: .init(field.rawValue))
        guard column >= 0 else { return nil }
        return (table.view(atColumn: column, row: row, makeIfNecessary: true) as? RecordCellView)?.textField
    }
}

private extension RecordRow {
    /// The Archive and tags mix kinds, so a column may not apply to every row.
    func hasTextCell(_ field: RecordField) -> Bool {
        // A note is about a follow-up.
        if field == .followUpNote, followUpOn == nil { return false }
        return field.style(for: kind) == .text && RecordField.fields(for: kind).contains(field)
    }
}
