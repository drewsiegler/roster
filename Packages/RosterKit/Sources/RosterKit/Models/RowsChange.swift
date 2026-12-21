import GRDB

/// Rows of any table, added, taken out or edited all at once. Undoing one only touches the columns it changed, and leaves
/// out whatever belongs to something that's gone.
public struct RowsChange: UndoableChange {
    /// In the order their rows can go in. They come out the other way around.
    enum Table: String, CaseIterable, Sendable {
        case tag, fieldDefinition, record, recordTag, fieldValue, link, interactionParticipant, stance, wikiLink, draft, notDuplicate

        var keys: [String] {
            switch self {
            case .tag, .fieldDefinition, .record, .link, .stance, .wikiLink: ["id"]
            case .recordTag: ["recordId", "tagId"]
            case .fieldValue: ["recordId", "fieldId"]
            case .interactionParticipant: ["interactionId", "recordId"]
            case .draft: ["kind"]
            case .notDuplicate: ["firstId", "secondId"]
            }
        }

        /// The columns that hold another table's ID.
        var parents: [String: String] {
            switch self {
            case .tag, .fieldDefinition, .record, .draft: [:]
            case .recordTag: ["recordId": "record", "tagId": "tag"]
            case .fieldValue: ["recordId": "record", "fieldId": "fieldDefinition"]
            case .link: ["fromId": "record", "toId": "record", "typeId": "linkType"]
            case .interactionParticipant: ["interactionId": "interaction", "recordId": "record"]
            case .stance: ["recordId": "record", "issueId": "record"]
            case .wikiLink: ["recordId": "record"]
            case .notDuplicate: ["firstId": "record", "secondId": "record"]
            }
        }
    }

    struct Key: Hashable, Sendable {
        var table: Table
        /// In the order of `Table.keys`.
        var values: [String]

        init(_ table: Table, _ values: String...) {
            self.table = table
            self.values = values
        }
    }

    /// By column name.
    typealias Values = [String: DatabaseValue]

    /// Changes nothing.
    public static let none = RowsChange()

    /// Whole rows.
    var adding: [Key: Values] = [:]
    var removing: Set<Key> = []
    /// Only the columns that change.
    var editing: [Key: Values] = [:]

    public var isEmpty: Bool { adding.isEmpty && removing.isEmpty && editing.isEmpty }
    public var recordIDs: Set<String> {
        Set((Array(adding.keys) + removing + editing.keys).filter { $0.table == .record }.map { $0.values[0] })
    }

    /// Drew's columns that it adds, takes out or edits.
    public var fieldIDs: Set<String> {
        Set((Array(adding.keys) + removing + editing.keys).filter { $0.table == .fieldDefinition }.map { $0.values[0] })
    }

    public func applied(to database: AppDatabase) throws -> RowsChange { try database.pool.write(apply) }

    /// Deleting more records or values than this writes the search index again, which is quicker than taking the words
    /// out one at a time. Undoing an import of 5,000 people would take almost a minute otherwise.
    static let bulk = 20

    /// - Returns: The opposite of what it did.
    func apply(_ db: Database) throws -> RowsChange {
        var undo = RowsChange()
        func removeAll() throws {
            for table in Table.allCases.reversed() {
                for key in removing where key.table == table { try Self.remove(key, db, undo: &undo) }
            }
        }
        if removing.count(where: { $0.table == .record || $0.table == .fieldValue }) > Self.bulk {
            try SearchIndex.deleteInBulk(db, removeAll)
        } else {
            try removeAll()
        }
        let fields = try FieldRepository.fetchFields(db)
        for table in Table.allCases {
            for (key, values) in editing where key.table == table {
                guard let old = try Self.row(key, db) else { continue }
                guard let values = Self.fitted(values, key, fields) else {
                    try Self.remove(key, db, undo: &undo)
                    continue
                }
                let new = values.filter { old[$0.key] != $0.value }
                guard !new.isEmpty, try Self.hasParents(new, table, db) else { continue }
                let columns = new.keys.sorted()
                try db.cachedStatement(sql: """
                    UPDATE OR IGNORE \(table.rawValue) SET \(columns.map { "\($0) = ?" }.joined(separator: ", ")) WHERE \(table.isKey)
                    """).execute(arguments: StatementArguments(columns.map { new[$0]! }) + StatementArguments(key.values))
                if db.changesCount > 0 { undo.editing[key] = old.filter { new[$0.key] != nil } }
            }
            for (key, values) in adding where key.table == table {
                guard let values = Self.fitted(values, key, fields), try Self.hasParents(values, table, db) else { continue }
                let columns = values.keys.sorted()
                try db.cachedStatement(sql: """
                    INSERT OR IGNORE INTO \(table.rawValue) (\(columns.joined(separator: ", ")))
                    VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))
                    """).execute(arguments: StatementArguments(columns.map { values[$0]! }))
                if db.changesCount > 0 { undo.removing.insert(key) }
            }
        }
        return undo
    }

    // MARK: Helpers

    private static func remove(_ key: Key, _ db: Database, undo: inout RowsChange) throws {
        guard let old = try row(key, db) else { return }
        try db.cachedStatement(sql: "DELETE FROM \(key.table.rawValue) WHERE \(key.table.isKey)").execute(arguments: StatementArguments(key.values))
        undo.adding[key] = old
    }

    private static func row(_ key: Key, _ db: Database) throws -> Values? {
        let statement = try db.cachedStatement(sql: "SELECT * FROM \(key.table.rawValue) WHERE \(key.table.isKey)")
        return try Row.fetchOne(statement, arguments: StatementArguments(key.values)).map { row in
            Dictionary(uniqueKeysWithValues: row.map { ($0.0, $0.1) })
        }
    }

    private static func hasParents(_ values: Values, _ table: Table, _ db: Database) throws -> Bool {
        for (column, parent) in table.parents {
            guard let id = values[column] else { continue }
            if try Bool.fetchOne(db.cachedStatement(sql: "SELECT EXISTS (SELECT 1 FROM \(parent) WHERE id = ?)"), arguments: [id]) != true { return false }
        }
        return true
    }

    /// Without the choices that Drew has deleted since. Nil if nothing is left.
    private static func fitted(_ values: Values, _ key: Key, _ fields: [CustomField]) -> Values? {
        guard key.table == .fieldValue, let field = fields.first(where: { $0.id == key.values[1] }), field.type.hasChoices else { return values }
        guard let left = field.value(choosing: field.choiceIDs(in: values["value"].flatMap(String.fromDatabaseValue))) else { return nil }
        return values.merging(["value": left.databaseValue]) { $1 }
    }
}

private extension RowsChange.Table {
    var isKey: String { keys.map { "\($0) = ?" }.joined(separator: " AND ") }
}
