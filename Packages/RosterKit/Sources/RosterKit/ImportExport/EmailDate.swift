import Foundation

/// An email's date, like `Wed, 16 Dec 2026 09:14:03 -0800 (PST)`.
enum EmailDate {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    /// Hours from UTC. Only older email apps write these.
    private static let zones = ["gmt": 0, "ut": 0, "utc": 0, "z": 0, "est": -5, "edt": -4, "cst": -6, "cdt": -5, "mst": -7, "mdt": -6, "pst": -8, "pdt": -7]

    /// Nil too if it's in a time zone Roster doesn't know. A guess would be wrong by hours without saying so.
    static func date(_ text: String) -> Date? {
        let pattern = /(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s*(?:GMT|UTC)?([+-])(\d{2}):?(\d{2})|\s+([A-Za-z]+))?/
        guard let match = text.firstMatch(of: pattern), let day = Int(match.1), let month = months.firstIndex(of: match.2.lowercased()),
              let year = Int(match.3), let hour = Int(match.4), let minute = Int(match.5)
        else { return nil }

        var offset = 0
        if let sign = match.7, let hours = match.8.flatMap({ Int($0) }), let minutes = match.9.flatMap({ Int($0) }) {
            offset = (hours * 60 + minutes) * (sign == "-" ? -60 : 60)
        } else if let name = match.10 {
            guard let hours = zones[name.lowercased()] else { return nil }
            offset = hours * 3600
        }
        guard let zone = TimeZone(secondsFromGMT: offset) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = DateComponents(
            year: year < 50 ? year + 2000 : year < 1000 ? year + 1900 : year, month: month + 1, day: day,
            hour: hour, minute: minute, second: min(match.6.flatMap { Int($0) } ?? 0, 59))
        return components.isValidDate(in: calendar) ? calendar.date(from: components) : nil
    }
}
