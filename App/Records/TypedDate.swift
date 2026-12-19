import Foundation

/// Dates as Drew types them, in the order this Mac uses.
enum TypedDate {
    private static func format(isDay: Bool) -> Date.FormatStyle {
        .init(date: .numeric, time: isDay ? .omitted : .shortened)
    }

    static func text(_ date: Date, isDay: Bool) -> String { date.formatted(format(isDay: isDay)) }

    /// Nil if it can't be read as a date, or as a date and a time.
    static func date(_ text: String, isDay: Bool) -> Date? {
        guard var date = try? Date(text, strategy: format(isDay: isDay).parseStrategy) else { return nil }
        let calendar = Calendar.current
        // 12/19/26 reads as the year 26.
        if calendar.component(.year, from: date) < 100 {
            guard let thisCentury = calendar.date(byAdding: .year, value: 2000, to: date) else { return nil }
            date = thisCentury
        }
        return says(text, date, isDay: isDay) ? date : nil
    }

    /// macOS reads 6/31 as 7/1, and ignores anything after the date. So this checks that the date it found, written out,
    /// has the same numbers and words as what Drew typed.
    private static func says(_ typed: String, _ date: Date, isDay: Bool) -> Bool {
        let written = text(date, isDay: isDay)
        let (typedNumbers, writtenNumbers) = (numbers(in: typed), numbers(in: written))
        return typedNumbers.count == writtenNumbers.count
            && zip(typedNumbers, writtenNumbers).allSatisfy { $0 == $1 || ($1 >= 1000 && $0 == $1 % 100) }
            && letters(in: typed) == letters(in: written)
    }

    private static func numbers(in text: String) -> [Int] {
        text.split { $0.wholeNumberValue == nil }.map { digits in
            digits.prefix(9).reduce(0) { $0 * 10 + ($1.wholeNumberValue ?? 0) }
        }
    }

    private static func letters(in text: String) -> String { text.lowercased().filter(\.isLetter) }
}
