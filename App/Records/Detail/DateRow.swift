import RosterKit
import SwiftUI

extension RecordRow {
    /// Campaigns start and end on a day. Events have times too.
    var hasDaysOnly: Bool { kind == .campaign }
}

/// A date that can be empty.
struct DateRow: View {
    let field: RecordField
    /// True for a calendar day with no time.
    let isDay: Bool
    @Binding var value: String?

    var body: some View {
        LabeledContent(field.title) {
            if let date {
                HStack(spacing: 4) {
                    DatePicker(field.title, selection: Binding { date } set: { set($0) }, displayedComponents: isDay ? .date : [.date, .hourAndMinute])
                        .labelsHidden()
                    Button("Clear \(field.title)", systemImage: "xmark.circle.fill") { value = nil }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
            } else {
                Button("Add Date") { set(Self.nextHour) }
            }
        }
    }

    private var date: Date? { Self.date(value, isDay: isDay) }

    private func set(_ date: Date) { value = Self.text(date, isDay: isDay) }

    static func date(_ value: String?, isDay: Bool) -> Date? {
        value.flatMap { isDay ? Timestamp.date(fromDay: $0) : Timestamp.date(from: $0) }
    }

    static func text(_ date: Date, isDay: Bool) -> String {
        isDay ? Timestamp.day(from: date) : Timestamp.string(from: date)
    }

    /// Events rarely start at 3:47.
    static var nextHour: Date {
        Calendar.current.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? .now
    }
}
