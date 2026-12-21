import Foundation

/// Dates the way spreadsheets write them. Numbers go day and month in the order the Mac writes them.
struct ImportedDate {
    private let formatter = DateFormatter()
    private let dayFormats: [String]
    private let momentFormats: [String]

    init(locale: Locale, zone: TimeZone) {
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.isLenient = false
        let order = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? "M/d/y"
        let dayFirst = (order.firstIndex(of: "d") ?? order.endIndex) < (order.firstIndex(of: "M") ?? order.endIndex)
        let numbers = dayFirst ? ["d/M/yyyy", "d/M/yy", "d.M.yyyy", "d-M-yyyy"] : ["M/d/yyyy", "M/d/yy", "M-d-yyyy"]
        dayFormats = ["yyyy-MM-dd", "yyyy/M/d", "yyyy.M.d"] + numbers + [
            "MMMM d, yyyy", "MMMM d yyyy", "MMM d, yyyy", "MMM d yyyy", "MMM. d, yyyy", "d MMMM yyyy", "d MMM yyyy",
            "EEEE, MMMM d, yyyy", "EEE, MMM d, yyyy",
        ]
        let times = [" h:mm a", " h:mma", " h:mm:ss a", " H:mm", " H:mm:ss"]
        momentFormats = ["yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"]
            + dayFormats.flatMap { day in times.map { day + $0 } }
    }

    /// Like `2026-03-04`. Nil if it isn't a date.
    func day(from text: String) -> String? {
        guard let date = parse(text, dayFormats) ?? parse(text, Array(momentFormats.prefix(4))) else { return nil }
        return Timestamp.day(from: date, in: formatter.timeZone)
    }

    /// The way the database stores a moment. A day alone is noon that day.
    func moment(from text: String) -> String? {
        if let date = Timestamp.date(from: text) ?? parse(text, momentFormats) { return Timestamp.string(from: date) }
        return day(from: text).flatMap { Timestamp.date(fromDay: $0, in: formatter.timeZone) }.map(Timestamp.string)
    }

    static func day(from text: String, locale: Locale, zone: TimeZone) -> String? {
        ImportedDate(locale: locale, zone: zone).day(from: text)
    }

    /// A year Roster could mean, so "3/4/26" doesn't become the year 26.
    private func parse(_ text: String, _ formats: [String]) -> Date? {
        guard text.count <= 40, text.contains(where: \.isNumber) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text), (1900...2200).contains(calendar.component(.year, from: date)) { return date }
        }
        return nil
    }
}
