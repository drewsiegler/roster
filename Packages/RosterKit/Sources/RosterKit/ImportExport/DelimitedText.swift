import Foundation

/// Reads a spreadsheet saved as CSV, with commas, semicolons or tabs between the cells.
public enum DelimitedText {
    public enum ReadError: Error, Equatable, Sendable {
        case empty, notText, isSpreadsheetFile, tooBig
        /// A quote that opens on this line and never closes, so the rest of the file would be one cell.
        case unclosedQuote(line: Int)
    }

    public static let largestFile = 50 * 1024 * 1024
    /// Not counting the headings.
    public static let mostRows = 50_000

    /// Every row has as many cells as the longest one. Blank rows and columns are left out, and each cell is trimmed.
    public static func rows(in data: Data) throws(ReadError) -> [[String]] {
        if data.count > largestFile { throw .tooBig }
        if isSpreadsheetFile(data) { throw .isSpreadsheetFile }
        var reader = Reader(bytes: Array(try text(of: data).utf8))
        let rows = try reader.read()
        if rows.isEmpty { throw .empty }
        var isUsed = Array(repeating: false, count: rows.map(\.count).max() ?? 0)
        for row in rows { for index in row.indices where !isUsed[index] && !row[index].isEmpty { isUsed[index] = true } }
        let used = isUsed.indices.filter { isUsed[$0] }
        return rows.map { row in row.count == used.count && used.count == isUsed.count ? row : used.map { $0 < row.count ? row[$0] : "" } }
    }

    /// An Excel or Numbers file, which is a zip archive, or Excel's older format.
    private static func isSpreadsheetFile(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
    }

    private static func text(of data: Data) throws(ReadError) -> String {
        var text: String?
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            text = eightBit(data.dropFirst(3))
        } else if data.starts(with: [0xFF, 0xFE]) {
            text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        } else if data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        } else if let encoding = sixteenBitWithoutMark(data) {
            text = String(data: data, encoding: encoding)
        } else {
            text = eightBit(data)
        }
        guard let text, !text.contains("\0") else { throw .notText }
        return text
    }

    /// UTF-8, or else the older Windows encoding that Excel still writes.
    private static func eightBit(_ data: Data) -> String? {
        String(data: data, encoding: .utf8) ?? mostlyUTF8(data) ?? String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }

    /// UTF-8 with a few bad bytes, which become �. In any other encoding, hardly any accent is good UTF-8.
    private static func mostlyUTF8(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        let bad = text.unicodeScalars.count { $0 == "\u{FFFD}" }, good = text.unicodeScalars.count { !$0.isASCII } - bad
        return good > bad ? text : nil
    }

    /// Text that's mostly plain letters has a zero in every other byte in UTF-16.
    static func sixteenBitWithoutMark(_ data: Data) -> String.Encoding? {
        let bytes = Array(data.prefix(512))
        let pairs = bytes.count / 2
        guard pairs >= 2 else { return nil }
        let evenZeros = stride(from: 0, to: pairs * 2, by: 2).count { bytes[$0] == 0 }
        let oddZeros = stride(from: 1, to: pairs * 2, by: 2).count { bytes[$0] == 0 }
        if oddZeros * 10 >= pairs * 4 && evenZeros * 10 < pairs { return .utf16LittleEndian }
        if evenZeros * 10 >= pairs * 4 && oddZeros * 10 < pairs { return .utf16BigEndian }
        return nil
    }
}

private struct Reader {
    private static let quote = UInt8(ascii: "\""), cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n")
    private static let space = UInt8(ascii: " "), tab = UInt8(ascii: "\t")
    private static let separators = [UInt8(ascii: ","), UInt8(ascii: ";"), tab]

    let bytes: [UInt8]
    private var index = 0
    private var line = 1

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func read() throws(DelimitedText.ReadError) -> [[String]] {
        let separator = takeSeparatorLine() ?? guessSeparator()
        var rows: [[String]] = []
        var row: [String] = []
        var cell: [UInt8] = []
        var quoteLine: Int?

        func endRow() throws(DelimitedText.ReadError) {
            row.append(Self.trimmed(cell))
            cell.removeAll(keepingCapacity: true)
            if row.contains(where: { !$0.isEmpty }) {
                rows.append(row)
                if rows.count > DelimitedText.mostRows + 1 { throw .tooBig }
            }
            row.removeAll(keepingCapacity: true)
        }

        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if quoteLine != nil {
                switch byte {
                case Self.quote where index < bytes.count && bytes[index] == Self.quote:
                    cell.append(Self.quote)
                    index += 1
                case Self.quote: quoteLine = nil
                case Self.cr, Self.lf:
                    takeLineEnding(byte)
                    cell.append(Self.lf)
                default: cell.append(byte)
                }
            } else {
                switch byte {
                case separator:
                    row.append(Self.trimmed(cell))
                    cell.removeAll(keepingCapacity: true)
                case Self.cr, Self.lf:
                    takeLineEnding(byte)
                    try endRow()
                case Self.quote where cell.allSatisfy({ $0 == Self.space || $0 == Self.tab }):
                    cell.removeAll(keepingCapacity: true)
                    quoteLine = line
                default: cell.append(byte)
                }
            }
        }
        if let quoteLine { throw .unclosedQuote(line: quoteLine) }
        try endRow()
        return rows
    }

    /// Counts a line, with a line feed after a carriage return as part of the same ending.
    private mutating func takeLineEnding(_ byte: UInt8) {
        if byte == Self.cr && index < bytes.count && bytes[index] == Self.lf { index += 1 }
        line += 1
    }

    /// Excel can start a file with a line like `sep=;` that says what's between the cells.
    private mutating func takeSeparatorLine() -> UInt8? {
        guard bytes.count >= 5, String(decoding: bytes[0..<4], as: UTF8.self).lowercased() == "sep=" else { return nil }
        guard bytes.count == 5 || bytes[5] == Self.cr || bytes[5] == Self.lf else { return nil }
        index = 5
        if index < bytes.count {
            index += 1
            takeLineEnding(bytes[5])
        }
        return bytes[4]
    }

    /// Whichever of comma, semicolon and tab is used most in the first line that has any of them, outside quotes.
    private func guessSeparator() -> UInt8 {
        var counts = [UInt8: Int]()
        var inQuotes = false
        var lines = 0
        for byte in bytes[index...] {
            if byte == Self.quote { inQuotes.toggle() }
            if inQuotes { continue }
            if Self.separators.contains(byte) { counts[byte, default: 0] += 1 }
            if byte == Self.lf || byte == Self.cr {
                lines += 1
                if !counts.isEmpty || lines >= 10 { break }
            }
        }
        return Self.separators.max { counts[$0, default: 0] < counts[$1, default: 0] }
            .flatMap { counts[$0, default: 0] > 0 ? $0 : nil } ?? Self.separators[0]
    }

    private static func trimmed(_ cell: [UInt8]) -> String {
        func isBlank(_ byte: UInt8) -> Bool { byte == space || byte == tab || byte == cr || byte == lf }
        guard let first = cell.firstIndex(where: { !isBlank($0) }), let last = cell.lastIndex(where: { !isBlank($0) }) else { return "" }
        return String(decoding: cell[first...last], as: UTF8.self)
    }
}
