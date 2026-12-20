import RosterKit
import SwiftUI

/// The columns Drew added to a kind, for changing them, and then one for each issue, for showing it. Settings has it as a
/// tab, and the main window as a sheet.
struct ColumnList: View {
    let records: RecordsModel
    @Bindable var columns: ColumnsModel
    @Environment(AppModel.self) private var model: AppModel?
    @FocusState private var isFocused: Bool

    private struct Line: Identifiable {
        /// The field's, or the issue's.
        var id: String
        var column: ColumnID
        var name: String
        var type: String
    }

    private var fields: [CustomField] { records.fields(of: columns.kind) }
    private var lines: [Line] {
        fields.map { Line(id: $0.id, column: .custom($0.id), name: $0.name, type: $0.type.title) }
            + records.offeredIssues(for: columns.kind).map { Line(id: $0.id, column: .stance($0.id), name: $0.stanceTitle, type: "Stance") }
    }
    /// Nil if it's an issue's, which can only be shown and hidden.
    private var selected: CustomField? { fields.first { $0.id == columns.selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Columns for")
                KeyboardPicker(title: "Kind", selection: $columns.kind, choices: RecordKind.allCases.map { ($0, $0.plural) }).fixedSize()
            }
            let lines = lines
            Table(lines, selection: $columns.selection) {
                TableColumn("Name", value: \.name).width(min: 120, ideal: 220)
                TableColumn("Type") { Text($0.type).foregroundStyle(.secondary) }.width(min: 90, ideal: 130)
                TableColumn("Show") { line in
                    Toggle("Show \(line.name)", isOn: Binding {
                        records.isShown(line.column, in: columns.kind)
                    } set: {
                        records.setShown($0, line.column, in: columns.kind)
                    }).labelsHidden()
                }
                .width(40)
            }
            .tableStyle(.bordered)
            .frame(height: 240)
            .overlay { if lines.isEmpty { Text("No columns of your own yet").foregroundStyle(.secondary) } }
            .focused($isFocused)
            .onDeleteCommand(perform: delete)
            .onKeyPress(.space) {
                guard let line = lines.first(where: { $0.id == columns.selection }) else { return .ignored }
                records.setShown(!records.isShown(line.column, in: columns.kind), line.column, in: columns.kind)
                return .handled
            }
            HStack {
                Button("New…", action: columns.add).keyboardShortcut("n")
                Button("Edit…") { if let selected { columns.edit(selected) } }.keyboardShortcut(.defaultAction).disabled(selected == nil)
                Button("Delete…", action: delete).disabled(selected == nil)
                Spacer()
                Button("Move Up", systemImage: "chevron.up") { move(-1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!canMove(-1))
                Button("Move Down", systemImage: "chevron.down") { move(1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(!canMove(1))
            }
            .labelStyle(.automatic)
            Text("This is their order in the detail column. In the table, drag their headers. ⌘N adds one, Return edits, Space shows or hides, Delete deletes, and ⌥⌘↑ and ⌥⌘↓ move.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            if columns.selection == nil { columns.selection = lines.first?.id }
            isFocused = true
        }
        .onChange(of: columns.kind) { columns.selection = lines.first?.id }
        .sheet(item: $columns.question) { question in
            Group {
                switch question {
                case .edit(let draft): ColumnEditor(records: records, draft: draft, onSave: select)
                case .delete(let field, let count): ColumnDeletion(field: field, count: count) { delete(field) }
                }
            }
            .background { if let protection = model?.protection { ScreenShareProtected(protection: protection) } }
        }
    }

    private func select(_ id: String) {
        guard let field = records.field(id) else { return }
        columns.kind = field.kind
        columns.selection = id
    }

    private func canMove(_ step: Int) -> Bool {
        fields.firstIndex { $0.id == columns.selection }.map { fields.indices.contains($0 + step) } ?? false
    }

    private func move(_ step: Int) {
        if let selected { records.moveColumn(selected.id, by: step) }
    }

    private func delete() {
        if let selected { records.askToDeleteColumn(selected, in: columns) }
    }

    /// Moves to the next column, so the keyboard keeps its place.
    private func delete(_ field: CustomField) {
        let index = fields.firstIndex(of: field) ?? 0
        records.deleteColumn(field.id)
        columns.selection = fields.isEmpty ? lines.first?.id : fields[min(index, fields.count - 1)].id
    }
}

private struct ColumnDeletion: View {
    let field: CustomField
    let count: Int
    let onConfirm: () -> Void

    var body: some View {
        ConfirmationView(title: "Delete the column “\(field.name)”?", action: "Delete Column", onConfirm: onConfirm) {
            Text(count == 0
                ? "There’s nothing in it. This can’t be undone."
                : "What’s in it for \(field.kind.count(count)) goes with it, and this can’t be undone. The \(field.kind.plural.lowercased()) stay.")
        }
    }
}

/// The same list in a sheet, from the Records menu and from a right-click on the table's header.
struct EditColumnsView: View {
    let records: RecordsModel
    let columns: ColumnsModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Columns").font(.headline)
            ColumnList(records: records, columns: columns)
            HStack {
                Spacer()
                Button("Done", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
