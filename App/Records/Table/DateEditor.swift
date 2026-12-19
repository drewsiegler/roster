import RosterKit
import SwiftUI

/// The calendar that opens from a date cell. Each change is saved as it's made.
struct DateEditor: View {
    let title: String
    /// True for a calendar day with no time.
    let isDay: Bool
    let value: String?
    let onChange: (String?) -> Void
    let onDone: () -> Void
    @State private var date: Date

    init(title: String, isDay: Bool, value: String?, onChange: @escaping (String?) -> Void, onDone: @escaping () -> Void) {
        self.title = title
        self.isDay = isDay
        self.value = value
        self.onChange = onChange
        self.onDone = onDone
        // An empty cell opens on the next hour, but stays empty until Drew picks something or clicks Done.
        _date = State(initialValue: DateRow.date(value, isDay: isDay) ?? DateRow.nextHour)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker(title, selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            if !isDay {
                DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
            }
            HStack {
                Button("Clear") {
                    onChange(nil)
                    onDone()
                }
                .disabled(value == nil)
                Spacer()
                Button("Done") {
                    save()
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .fixedSize()
        .onChange(of: date) { save() }
    }

    private func save() { onChange(DateRow.text(date, isDay: isDay)) }
}
