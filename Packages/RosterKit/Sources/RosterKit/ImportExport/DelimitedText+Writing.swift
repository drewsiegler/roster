import Foundation

extension DelimitedText {
    /// A CSV file the way Excel, Numbers and Google Sheets read it: UTF-8 with a byte order mark, commas between cells,
    /// and Windows line endings. A cell a spreadsheet would run as a formula gets an apostrophe in front.
    public static func csv(_ rows: [[String]]) -> Data {
        var text = "\u{FEFF}"
        for row in rows {
            text += row.map { quoted(guarded($0)) }.joined(separator: ",")
            text += "\r\n"
        }
        return Data(text.utf8)
    }

    /// An imported list could hide a formula that sends data out when the file is opened in Excel, so a cell that
    /// starts like one gets an apostrophe, which spreadsheets take to mean text. Phone numbers and negative numbers stay
    /// as they are.
    static func guarded(_ cell: String) -> String {
        guard let first = cell.unicodeScalars.first else { return cell }
        switch first {
        case "=", "@", "\t", "\r":
            return "'" + cell
        case "+", "-":
            let rest = cell.unicodeScalars.dropFirst()
            let isNumber = rest.contains { CharacterSet.decimalDigits.contains($0) && $0.isASCII }
                && rest.allSatisfy { ("0"..."9").contains($0) || " ().,-".unicodeScalars.contains($0) }
            return isNumber ? cell : "'" + cell
        default:
            return cell
        }
    }

    /// Takes off the apostrophe `guarded` put in front, so an exported file imports back the same.
    static func unguarded(_ cell: String) -> String {
        let scalars = cell.unicodeScalars
        guard scalars.first == "'", let second = scalars.dropFirst().first, "=+-@\t\r".unicodeScalars.contains(second) else { return cell }
        return String(cell.dropFirst())
    }

    /// Quotes only where a reader needs them. Semicolons and tabs are quoted too, so nothing takes them for the
    /// separator.
    private static func quoted(_ cell: String) -> String {
        let needsQuotes = cell.unicodeScalars.contains { ",\";\t\r\n".unicodeScalars.contains($0) }
            || cell.first?.isWhitespace == true || cell.last?.isWhitespace == true
        return needsQuotes ? "\"" + cell.replacing("\"", with: "\"\"") + "\"" : cell
    }
}
