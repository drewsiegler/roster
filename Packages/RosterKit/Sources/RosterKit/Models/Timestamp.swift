import Foundation

/// The two date formats in the database. Both sort correctly as text.
public enum Timestamp {
    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let wholeSeconds = Date.ISO8601FormatStyle()
    private static let day = Date.ISO8601FormatStyle().year().month().day()

    /// UTC, like `2026-12-19T18:30:00.000Z`.
    public static func string(from date: Date) -> String { date.formatted(style) }

    public static func date(from string: String) -> Date? {
        (try? style.parse(string)) ?? (try? wholeSeconds.parse(string))
    }

    /// The calendar day it is in `zone`.
    public static func day(from date: Date, in zone: TimeZone = .current) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day())
    }

    /// Noon on that day. Some places skip midnight when the clocks change, but none skip noon.
    public static func date(fromDay string: String, in zone: TimeZone = .current) -> Date? {
        guard isDay(string) else { return nil }
        let parts = string.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// When the day began, that many days before `date`.
    public static func startOfDay(_ days: Int, daysBefore date: Date, in zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return string(from: calendar.startOfDay(for: calendar.date(byAdding: .day, value: -days, to: date)!))
    }

    /// The day that many days after another one. Nil if `day` isn't one.
    public static func day(_ days: Int, after day: String) -> String? {
        let utc = TimeZone.gmt
        return date(fromDay: day, in: utc).map { Self.day(from: $0.addingTimeInterval(Double(days) * 86_400), in: utc) }
    }

    /// A calendar day with no time, like `2026-12-19`.
    public static func isDay(_ string: String) -> Bool {
        guard string.count == 10, let date = try? day.parse(string) else { return false }
        return date.formatted(day) == string
    }
}
