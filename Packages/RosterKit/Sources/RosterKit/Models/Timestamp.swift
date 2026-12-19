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

    /// A calendar day with no time, like `2026-12-19`.
    public static func isDay(_ string: String) -> Bool {
        guard string.count == 10, let date = try? day.parse(string) else { return false }
        return date.formatted(day) == string
    }
}
