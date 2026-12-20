import Foundation

/// The names and contact info that didn't fit in a record's own fields. They're listed at the end of its notes, where
/// Drew can read and change them.
struct OtherContactInfo: Equatable {
    struct Line: Equatable {
        var field: RecordField
        var value: String
    }

    static let fields: [RecordField] = [.email, .phone, .website, .address]
    private static let alsoKnownAs = "Also known as: ", heading = "Other contact info"

    /// The rest of the notes.
    var text = ""
    var names: [String] = []
    var lines: [Line] = []

    /// Takes the lists out of some notes.
    init(notes: String) {
        var left: [Substring] = []
        var rest = notes.split(separator: /\R/, omittingEmptySubsequences: false)[...]
        func isBlank(_ line: Substring?) -> Bool { line?.allSatisfy(\.isWhitespace) ?? true }
        while let line = rest.popFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(Self.alsoKnownAs) {
                names.append(String(trimmed.dropFirst(Self.alsoKnownAs.count)))
            } else if [Self.heading, Self.heading + ":"].contains(trimmed), let first = rest.first.flatMap(Self.line) {
                lines.append(first)
                rest.removeFirst()
                while let next = rest.first.flatMap(Self.line) {
                    lines.append(next)
                    rest.removeFirst()
                }
            } else {
                left.append(line)
                continue
            }
            // Or the blank lines before and after the list would add up.
            while isBlank(left.last), let next = rest.first, isBlank(next) { rest.removeFirst() }
        }
        text = left.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The notes with the lists at the end.
    var notes: String {
        let names = names.map { Self.alsoKnownAs + $0 }
        let lines = Self.fields.flatMap { field in lines.filter { $0.field == field } }.map { "\($0.field.title): \($0.value)" }
        return [text, names.joined(separator: "\n"), lines.isEmpty ? "" : ([Self.heading] + lines).joined(separator: "\n")]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Adds the ones that aren't in the lists yet.
    mutating func add(names more: [String] = [], lines others: [Line] = []) {
        for name in more where !names.contains(where: { $0.readsAs == name.readsAs }) { names.append(name) }
        for line in others where !lines.contains(where: { $0.isSame(as: line) }) { lines.append(line) }
    }

    private static func line(_ text: Substring) -> Line? {
        for field in fields where text.trimmingPrefix(while: \.isWhitespace).hasPrefix(field.title + ": ") {
            let value = text.trimmingPrefix(while: \.isWhitespace).dropFirst(field.title.count + 2).trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : Line(field: field, value: value)
        }
        return nil
    }
}

extension OtherContactInfo.Line {
    func isSame(as other: Self) -> Bool { field == other.field && SameValue.key(value, of: field) == SameValue.key(other.value, of: field) }
}
