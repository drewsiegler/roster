import Foundation

/// Reads contact cards (`.vcf` files) in versions 2.1, 3.0 and 4.0. Roster has its own reader, because Apple's stops at
/// a damaged card without saying so, and leaves out the categories.
public enum ContactCards {
    public struct Cards: Equatable, Sendable {
        public var records: [ImportedRecord] = []
        /// Cards that never end, which are left out.
        public var damaged = 0
    }

    public enum ReadError: Error, Equatable, Sendable {
        case empty, notCards, tooBig
    }

    /// Photos make cards big, so this is more than a spreadsheet may be.
    public static let largestFiles = 500 * 1024 * 1024
    public static let mostCards = 50_000

    /// - Parameter orgLabel: How a person is linked to the companies on their card. With none, the companies and the
    ///   title go in the notes.
    public static func records(in files: [Data], orgLabel: LinkLabel?) throws(ReadError) -> Cards {
        guard files.reduce(0, { $0 + $1.count }) <= largestFiles else { throw .tooBig }
        var cards = Cards()
        for file in files {
            let read = try eightBit(file).withUnsafeBytes { CardReader.read($0.bindMemory(to: UInt8.self)) }
            guard read.sawCard else { throw .notCards }
            cards.damaged += read.damaged
            cards.records += read.cards.map { CardRecord.record($0, orgLabel: orgLabel) }
            guard cards.records.count + cards.damaged <= mostCards else { throw .tooBig }
        }
        return cards
    }

    /// UTF-8, or the 8-bit encoding the cards say. A 16-bit file is turned into UTF-8 first.
    private static func eightBit(_ data: Data) throws(ReadError) -> Data {
        guard data.contains(where: { !isBlank($0) }) else { throw .empty }
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return data.dropFirst(3) }
        let (encoding, body): (String.Encoding?, Data) =
            if data.starts(with: [0xFF, 0xFE]) { (.utf16LittleEndian, data.dropFirst(2)) }
            else if data.starts(with: [0xFE, 0xFF]) { (.utf16BigEndian, data.dropFirst(2)) }
            else { (DelimitedText.sixteenBitWithoutMark(data), data) }
        if let encoding {
            guard let text = String(data: body, encoding: encoding), !text.contains("\0") else { throw .notCards }
            return Data(text.utf8)
        }
        let hasZero = data.withUnsafeBytes { memchr($0.baseAddress, 0, $0.count) != nil }
        guard !hasZero else { throw .notCards }
        return data
    }

    private static func isBlank(_ byte: UInt8) -> Bool { [0x20, 0x09, 0x0D, 0x0A].contains(byte) }
}
