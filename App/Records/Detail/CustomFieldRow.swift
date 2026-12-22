import RosterKit
import SwiftUI

/// One of Drew's columns in the detail column.
struct CustomFieldRow: View {
    let records: RecordsModel
    let record: Record
    let field: CustomField
    let focus: FocusState<DetailFocus?>.Binding
    /// Saves what's typed and takes the cursor out of it, so ⌘Z can undo what happens next.
    let leaveTextField: () -> Void
    @Environment(AppModel.self) private var model: AppModel?
    @State private var isChoosingDate = false

    private var value: String? { records.detailValues[field.id] }

    var body: some View {
        switch field.type {
        case .text, .number, .url:
            textField
        case .longText:
            NamedTextField(field.name, text: text, axis: .vertical)
                .focused(focus, equals: .field(.custom(field.id)))
                .onSubmit { records.saveDrafts() }
        case .date:
            HStack {
                textField
                Button("Choose \(field.name)", systemImage: "calendar") { isChoosingDate = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .popover(isPresented: $isChoosingDate, arrowEdge: .bottom) {
                        DateEditor(title: field.name, isDay: true, value: value, onChange: set) { isChoosingDate = false }
                            .background { if let protection = model?.protection { ScreenShareProtected(protection: protection) } }
                    }
            }
        case .checkbox:
            LabeledContent(field.name) {
                KeyboardToggle(field.name, isOn: Binding { value != nil } set: { set($0 ? "1" : nil) })
                    .labelsHidden()
                    .toggleStyle(.checkbox)
            }
        case .choice:
            LabeledContent(field.name) {
                KeyboardPicker(
                    title: field.name, selection: Binding { field.choiceIDs(in: value).first } set: { set($0) },
                    choices: [(value: nil, name: "None")] + field.choices.map { (value: $0.id, name: $0.name) })
            }
        case .multiChoice:
            LabeledContent(field.name) {
                ChoiceToggles(records: records, field: field, recordID: record.id, isInLine: true, willChange: leaveTextField)
            }
        }
    }

    private var textField: some View {
        NamedTextField(field.name, text: text, prompt: field.type == .date ? Text(TypedDate.text(.now, isDay: true)) : nil)
            .focused(focus, equals: .field(.custom(field.id)))
            .onSubmit { records.saveDrafts() }
    }

    private var text: Binding<String> {
        Binding { records.text(of: .custom(field.id), in: record) } set: { records.type($0, in: .custom(field.id), of: record.id) }
    }

    private func set(_ value: String?) {
        // The view can outlast its record for a moment.
        guard records.detail?.id == record.id else { return }
        leaveTextField()
        records.setValue(value, of: field, for: [record.id])
    }
}
