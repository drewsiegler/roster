import Foundation

/// Dates as Drew types them, in the order this Mac uses.
enum TypedDate {
    private static func format(isDay: Bool) -> Date.FormatStyle {
        .init(date: .numeric, time: isDay ? .omitted : .shortened)
    }

    static func text(_ date: Date, isDay: Bool) -> String { date.formatted(format(isDay: isDay)) }

    /// Nil if it can't be read as a date, or as a date and a time.
    static func date(_ text: String, isDay: Bool) -> Date? {
        guard let date = try? Date(text, strategy: format(isDay: isDay).parseStrategy) else { return nil }
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        // 12/19/26 reads as the year 26.
        return year < 100 ? calendar.date(byAdding: .year, value: 2000, to: date) : date
    }
}
