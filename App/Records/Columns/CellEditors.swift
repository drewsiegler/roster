import RosterKit
import SwiftUI

/// The popover for a cell that can have several choices. Each one is saved as it's ticked.
struct ChoicesEditor: View {
    let records: RecordsModel
    let field: CustomField
    let recordID: String
    let onDone: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChoiceToggles(records: records, field: field, recordID: recordID)
                .focused($isFocused)
            HStack {
                Spacer()
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(minWidth: 180)
        .fixedSize()
        .onAppear { isFocused = true }
    }
}

/// A checkbox for each choice.
struct ChoiceToggles: View {
    let records: RecordsModel
    let field: CustomField
    let recordID: String
    /// Next to each other, where there's less room.
    var isInLine = false
    var willChange: () -> Void = {}

    var body: some View {
        (isInLine ? AnyLayout(FlowLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 5))) {
            ForEach(field.choices) { choice in KeyboardToggle(choice.name, isOn: isOn(choice.id)) }
        }
        // A form would make them switches.
        .toggleStyle(.checkbox)
    }

    private func isOn(_ choice: String) -> Binding<Bool> {
        func chosen() -> Set<String> { Set(field.choiceIDs(in: records.detailValues[field.id])) }
        return Binding { chosen().contains(choice) } set: { isOn in
            // The view can outlast its record for a moment.
            guard records.detail?.id == recordID else { return }
            willChange()
            let chosen = isOn ? chosen().union([choice]) : chosen().subtracting([choice])
            records.setValue(field.value(choosing: chosen), of: field, for: [recordID])
        }
    }
}

/// The popover for a cell with long text. It's saved when the popover closes, and Esc leaves it as it was.
struct LongTextEditor: View {
    let records: RecordsModel
    let field: CustomField
    let record: Record
    let onDone: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            TextEditor(text: Binding {
                records.text(of: .custom(field.id), in: record)
            } set: {
                records.type($0, in: .custom(field.id), of: record.id)
            })
            .font(.body)
            .autocorrectionDisabled()
            .writingToolsBehavior(.disabled)
            .accessibilityLabel(field.name)
            .focused($isFocused)
            .frame(width: 340, height: 160)
            Button("Done", action: onDone).keyboardShortcut(.return)
        }
        .padding(12)
        .onExitCommand {
            records.discardDraft(of: .custom(field.id), in: record.id)
            onDone()
        }
        .onAppear { isFocused = true }
    }
}
