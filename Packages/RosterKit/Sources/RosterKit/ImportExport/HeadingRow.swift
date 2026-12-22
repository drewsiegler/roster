import Foundation

/// Tells whether a spreadsheet's first row is headings, or the first person.
public enum HeadingRow {
    /// Someone's email is never a heading. A phone number, a web address or a day is one only next to a heading that Roster
    /// knows, like the meetings in a sign-in sheet.
    ///
    /// - Parameter fields: Drew's columns, which count as headings Roster knows.
    public static func isLikely(
        _ row: [String], fields: [CustomField] = [], locale: Locale = .autoupdatingCurrent, zone: TimeZone = .autoupdatingCurrent
    ) -> Bool {
        if row.contains(where: isEmail) { return false }
        let names = Set(fields.map(\.name.readsAs))
        if row.contains(where: { ImportGuess.isKnown($0) || names.contains($0.readsAs) }) { return true }
        let dates = ImportedDate(locale: locale, zone: zone)
        return !row.contains { isPhone($0) || ImportGuess.isURL($0) || dates.day(from: $0) != nil }
    }

    /// The whole cell is one email.
    static func isEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].dropFirst().dropLast().contains(".") && !text.contains(where: \.isWhitespace)
    }

    /// The whole cell is one phone number, with an area code. A ZIP code with its last four digits is one short.
    static func isPhone(_ text: String) -> Bool {
        let digits = text.count(where: \.isWholeNumber)
        return (10...15).contains(digits) && text.allSatisfy { $0.isWholeNumber || " ()+-./".contains($0) }
    }
}
