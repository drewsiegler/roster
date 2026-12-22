import RosterKit
import SwiftUI

/// Types when a campaign or event starts and ends. The date controls in the detail column need the mouse, unless
/// Keyboard Navigation is on in System Settings.
struct SetDatesView: View {
    let records: RecordsModel
    let record: RecordRow
    @Environment(\.dismiss) private var dismiss
    @State private var starts: String
    @State private var ends: String
    @State private var complaint: String?
    @FocusState private var isFocused: Bool

    init(records: RecordsModel, record: RecordRow) {
        self.records = records
        self.record = record
        func text(_ value: String?) -> String {
            DateRow.date(value, isDay: record.hasDaysOnly).map { TypedDate.text($0, isDay: record.hasDaysOnly) } ?? ""
        }
        _starts = State(initialValue: text(record.startsAt))
        _ends = State(initialValue: text(record.endsAt))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set Dates").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline) {
                row("Starts", $starts).focused($isFocused)
                row("Ends", $ends)
            }
            if let complaint { Text(complaint).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set") {
                    complaint = records.setDates(starts: starts, ends: ends, of: record.id)
                    if complaint == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 320)
        .onAppear { isFocused = true }
    }

    private func row(_ title: String, _ text: Binding<String>) -> some View {
        GridRow {
            Text(title)
            NamedTextField(title, text: text, prompt: Text("Like \(TypedDate.text(DateRow.nextHour, isDay: record.hasDaysOnly))"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
                .onChange(of: text.wrappedValue) { complaint = nil }
        }
    }
}
