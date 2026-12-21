/// What an import would make, for Drew to look over. An import only adds records: it never merges or changes one.
public struct ImportPreview: Equatable, Sendable {
    /// Who a row looks like, in Roster or earlier in the file, and why. By the same rules as Find Duplicates.
    public struct Lookalike: Equatable, Sendable {
        public var name: String
        public var reason: DuplicateGroup.Reason
        public var isInFile: Bool

        public init(name: String, reason: DuplicateGroup.Reason, isInFile: Bool) {
            self.name = name
            self.reason = reason
            self.isInFile = isInFile
        }
    }

    public struct Row: Identifiable, Equatable, Sendable {
        /// Its place in the file.
        public let id: Int
        public var record: ImportedRecord
        public var looksLike: Lookalike?
        public var isSkipped: Bool
        /// Values that don't fit their column, which go in the notes instead.
        public var unfitting: Int
    }

    public struct NewColumn: Equatable, Sendable {
        /// What `ImportedRecord.newValues` calls it.
        public var key: String
        public var name: String
        public var kind: RecordKind
        public var type: FieldType
        /// For a choice column, the ones in the file, in the order they first come.
        public var choices: [String] = []
    }

    /// A name in a linked-record column. It's the same however it's written.
    public struct LinkedName: Hashable, Sendable {
        public var kind: RecordKind
        /// As it was first written.
        public var name: String
        let key: String

        init(kind: RecordKind, name: String) {
            self.kind = kind
            self.name = name
            let tokens = DuplicateFinder.tokens(name, isPerson: kind == .person)
            key = tokens.isEmpty ? name.readsAs : tokens.joined(separator: " ")
        }

        public static func == (a: LinkedName, b: LinkedName) -> Bool { a.kind == b.kind && a.key == b.key }
        public func hash(into hasher: inout Hasher) {
            hasher.combine(kind)
            hasher.combine(key)
        }
    }

    public init() {}

    /// The ones that look like someone come first, then the rest, each in the file's order.
    public var rows: [Row] = []
    /// Rows with neither a name nor an email.
    public var skipped = 0
    public var newColumns: [NewColumn] = []
    /// Names that more than one record in Roster has, oldest first. Drew chooses which one for each.
    public var ambiguous: [LinkedName: [RecordMatch]] = [:]
    /// Record IDs. A name that isn't chosen links to the oldest one.
    public var chosen: [LinkedName: String] = [:]

    public var unfitting: Int { rows.reduce(0) { $0 + $1.unfitting } }
    public var lookalikes: Int { rows.count { $0.looksLike != nil } }
    public var toCreate: Int { rows.count { !$0.isSkipped } }

    public mutating func skipLookalikes() {
        for index in rows.indices where rows[index].looksLike != nil { rows[index].isSkipped = true }
    }
}
