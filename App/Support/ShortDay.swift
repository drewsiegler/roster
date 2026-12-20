import Foundation

/// A date the way people say it.
enum ShortDay {
    /// Like "Dec 3". The year is there only if it isn't this one.
    static func text(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return date.formatted(isThisYear ? style : style.year())
    }
}
