import Foundation

/// The top of an email that was saved as a file (`.eml`): who it's from and to, its subject and its date.
///
/// Roster never reads the message or its attachments. They start at the first blank line, and this stops there. A file comes
/// in 4 KB at a time, so the start of a message can come along with the last of the headers. It's cut off without a look.
public struct EmailHeaders: Hashable, Sendable {
    /// Someone the email is from or to.
    public struct Mailbox: Codable, Hashable, Sendable {
        /// Nil if the email only gives the address.
        public let name: String?
        public let address: String

        public init(name: String?, address: String) { (self.name, self.address) = (name, address) }

        /// The name to add them with. "Example, Jordan" is how some work email writes Jordan Example. Without a name, it's
        /// the address.
        public var fullName: String {
            guard let name else { return address }
            let parts = name.split(separator: ",", omittingEmptySubsequences: false).map { $0.split(separator: " ") }
            guard parts.count == 2, parts[0].count == 1, (1...3).contains(parts[1].count),
                  parts[1].allSatisfy({ $0.allSatisfy { $0.isLetter || "-.’'".contains($0) } && !Self.suffixes.contains($0.lowercased().filter(\.isLetter)) })
            else { return name }
            return (parts[1] + parts[0]).joined(separator: " ")
        }

        /// What can come after a comma that isn't a first name.
        private static let suffixes: Set<String> = [
            "jr", "sr", "ii", "iii", "iv", "md", "do", "phd", "edd", "jd", "esq", "rn", "np", "dds", "cpa", "msw", "lcsw", "mph", "mba", "ma", "ms", "inc", "llc",
        ]
    }

    public enum ReadError: Error, Equatable, Sendable { case notAnEmail }

    /// Empty if it has none.
    public let subject: String
    /// Nil if it has none, or it can't be read.
    public let date: Date?
    /// Whoever it's from, then whoever it's to, then the copies. Each address is there once.
    public let people: [Mailbox]

    public static func read(_ url: URL) throws -> EmailHeaders {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try EmailHeaders(head: head(of: file))
    }

    /// Longer than any email's own headers.
    private static let longestHead = 1024 * 1024

    /// Everything before the first blank line.
    static func head(of file: FileHandle) throws -> Data {
        var data = Data(), isFromOldMac = false
        while data.count < longestHead, let more = try file.read(upToCount: 4096), !more.isEmpty {
            // The blank line can be split between two reads.
            let start = max(0, data.count - 3)
            data.append(more)
            isFromOldMac = isFromOldMac || endsLinesWithReturns(data)
            if isFromOldMac { data.replaceSubrange(start..., with: data[start...].map { $0 == 0x0D ? 0x0A : $0 }) }
            if let end = blankLine(in: data, from: start) { return data.prefix(end) }
        }
        return data
    }

    /// True if lines end with only a carriage return, as they did in old Mac apps. Going by the first line is enough.
    private static func endsLinesWithReturns(_ data: Data) -> Bool {
        guard let end = data.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }), data[end] == 0x0D else { return false }
        return data[end...].first { $0 != 0x0D }.map { $0 != 0x0A } ?? false
    }

    /// Where the first blank line starts, if there is one. A file that was converted twice has two carriage returns in it.
    private static func blankLine(in data: Data, from start: Int) -> Int? {
        func isBlank(at index: Int) -> Bool { data[index...].first { $0 != 0x0D } == 0x0A }
        if start == 0, isBlank(at: 0) { return 0 }
        return data[start...].indices.first { data[$0] == 0x0A && isBlank(at: $0 + 1) }.map { $0 + 1 }
    }

    init(head: Data) throws(ReadError) {
        let fields = Self.fields(in: head)
        func values(_ name: String) -> [String] { fields.filter { $0.name == name }.map(\.value) }
        let lists = ["from", "to", "cc"].flatMap(values)
        if lists.isEmpty { throw .notAnEmail }
        people = Self.withoutRepeats(lists.flatMap(MailboxList.mailboxes))
        subject = Self.cleaned(EncodedText.decodingWords(in: values("subject").first ?? ""))
        date = values("date").first.flatMap(EmailDate.date)
    }

    /// Each header with its lines joined. A line that starts with a space goes on from the one before it.
    private static func fields(in head: Data) -> [(name: String, value: String)] {
        var lines: [[UInt8]] = []
        for line in head.split(separator: 0x0A) {
            let line = line.prefix(upTo: line.lastIndex { $0 != 0x0D }.map { $0 + 1 } ?? line.startIndex)
            if let first = line.first, first == 0x20 || first == 0x09, !lines.isEmpty {
                lines[lines.count - 1] += line
            } else {
                lines.append(Array(line))
            }
        }
        return lines.compactMap { line in
            guard let colon = line.firstIndex(of: UInt8(ascii: ":")) else { return nil }
            let name = String(decoding: line[..<colon], as: UTF8.self).trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[(colon + 1)...]
            let text = String(validating: value, as: UTF8.self) ?? String(bytes: value, encoding: .windowsCP1252)
            return (name, text ?? String(decoding: value, as: UTF8.self))
        }
    }

    private static func withoutRepeats(_ all: [Mailbox]) -> [Mailbox] {
        var people: [Mailbox] = [], places: [String: Int] = [:]
        for mailbox in all {
            guard let place = places[mailbox.address.lowercased()] else {
                places[mailbox.address.lowercased()] = people.count
                people.append(mailbox)
                continue
            }
            if people[place].name == nil { people[place] = Mailbox(name: mailbox.name, address: people[place].address) }
        }
        return people
    }

    /// On one line, without the invisible characters that can make text look like something else. The two that join
    /// letters and emoji stay.
    static func cleaned(_ text: String) -> String {
        let joiners: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                scalars.append(" ")
            } else if joiners.contains(scalar) || ![.control, .format].contains(scalar.properties.generalCategory) {
                scalars.append(scalar)
            }
        }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }
}
