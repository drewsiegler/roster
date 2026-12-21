import GRDB

/// Finds who each row of an import looks like, in Roster or earlier in the file, by the rules Find Duplicates uses.
struct ImportLookalikes {
    private struct Seen {
        var name: String
        var isInFile: Bool
    }

    private struct Keys {
        var kind: RecordKind
        var emails: [String]
        var phones: [String]
        var tokens: [String]

        /// Each with the kind in front, because only records of the same kind can be the same.
        func keys(_ reason: DuplicateGroup.Reason) -> [String] {
            let keys = switch reason {
            case .email: emails
            case .phone: phones
            case .name: tokens.isEmpty ? [] : [tokens.joined(separator: " ")]
            case .similarName: tokens.last.map { [$0] } ?? []
            }
            return Set(keys).sorted().map { "\(kind.rawValue) \($0)" }
        }
    }

    private var seen: [DuplicateGroup.Reason: [String: Seen]] = [:]
    /// People with more than one word in their name, by their last word.
    private var surnames: [String: [(tokens: [String], seen: Seen)]] = [:]
    /// How many in Roster and the file have each email and phone. One that more than `Merge.limit` share says nothing.
    private var counts: [String: Int] = [:]

    /// - Parameter file: The rows of the file, in its order.
    init(_ kinds: Set<RecordKind>, file: [ImportedRecord], _ db: Database) throws {
        var all: [Keys] = []
        for kind in kinds {
            let sql = "SELECT id, name, email, phone, notes FROM record WHERE kind = ? AND archivedAt IS NULL ORDER BY rowid"
            for row in try Row.fetchAll(db, sql: sql, arguments: [kind]) {
                let candidate = DuplicateFinder.Candidate(id: row[0], name: row[1], email: row[2], phone: row[3], notes: row[4])
                let keys = Keys(
                    kind: kind, emails: DuplicateFinder.emails(candidate), phones: DuplicateFinder.phones(candidate),
                    tokens: DuplicateFinder.tokens(candidate.name, isPerson: kind == .person))
                add(keys, Seen(name: candidate.name, isInFile: false))
                all.append(keys)
            }
        }
        for keys in all + file.map(Self.keys) {
            for key in keys.keys(.email) + keys.keys(.phone) { counts[key, default: 0] += 1 }
        }
    }

    /// Who this row looks like, by the surest reason. Call it for each row in the file's order.
    mutating func next(_ record: ImportedRecord) -> ImportPreview.Lookalike? {
        let keys = Self.keys(of: record)
        defer { add(keys, Seen(name: RecordRepository.cleaned(record.name) ?? record.name, isInFile: true)) }
        for reason in [DuplicateGroup.Reason.email, .phone, .name] {
            for key in keys.keys(reason) where reason == .name || counts[key, default: 0] <= Merge.limit {
                if let hit = seen[reason]?[key] { return .init(name: hit.name, reason: reason, isInFile: hit.isInFile) }
            }
        }
        // Two at a time, as Find Duplicates does: Jo Lee and Jordan Lee, but not Jordan Lee and Jordan M. Lee's brother.
        guard record.kind == .person, keys.tokens.count > 1, let surname = keys.keys(.similarName).first else { return nil }
        for other in surnames[surname] ?? [] where other.tokens != keys.tokens {
            let (first, second) = (other.tokens[0], keys.tokens[0])
            if first.hasPrefix(second) || second.hasPrefix(first) { return .init(name: other.seen.name, reason: .similarName, isInFile: other.seen.isInFile) }
        }
        return nil
    }

    private mutating func add(_ keys: Keys, _ name: Seen) {
        for reason in [DuplicateGroup.Reason.email, .phone, .name] {
            for key in keys.keys(reason) where seen[reason]?[key] == nil { seen[reason, default: [:]][key] = name }
        }
        if keys.kind == .person, keys.tokens.count > 1, let surname = keys.keys(.similarName).first {
            surnames[surname, default: []].append((keys.tokens, name))
        }
    }

    private static func keys(of record: ImportedRecord) -> Keys {
        func values(_ field: RecordField) -> [String] {
            ([record.values[.field(field)]].compactMap(\.self) + record.extraContacts.filter { $0.field == field }.map(\.value))
                .compactMap { RecordRepository.cleaned($0) }
        }
        return Keys(
            kind: record.kind, emails: values(.email).map { $0.lowercased() }, phones: values(.phone).compactMap(SameValue.phone),
            tokens: DuplicateFinder.tokens(record.name, isPerson: record.kind == .person))
    }
}
