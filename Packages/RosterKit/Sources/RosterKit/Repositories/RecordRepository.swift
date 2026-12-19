import Foundation
import GRDB

public enum RecordError: Error, Equatable {
    case emptyName
    /// The record's kind has no such field, or the field can't be set this way.
    case fieldDoesNotApply
    case unknownLevel
    /// A date or status that isn't in the right form.
    case invalidValue
    /// Only archived records can be deleted forever.
    case notArchived
}

/// Reads and changes records. A change to several records happens to all of them or to none.
public struct RecordRepository: Sendable {
    static let statuses = ["active", "paused", "won", "lost"]

    let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    private var timestamp: String { Timestamp.string(from: now()) }

    // MARK: Reading

    public func record(id: String) throws -> Record? {
        try database.pool.read { try Self.fetchRecord($0, id: id) }
    }

    static func fetchRecord(_ db: Database, id: String) throws -> Record? {
        let sql = "SELECT \(RecordRow.columns), record.notes FROM record WHERE id = ?"
        guard let row = try Row.fetchOne(db, sql: sql, arguments: [id]) else { return nil }
        var rows = [RecordRow(row: row)]
        try RecordRow.addTags(to: &rows, db)
        return Record(row: rows[0], notes: row[RecordRow.columnCount])
    }

    /// Both ladders for orgs, from most opposed to most engaged.
    public func engagementLevels(for kind: RecordKind) throws -> [EngagementLevel] {
        try database.pool.read { db in
            try Row.fetchAll(db, sql: "SELECT rank, name FROM engagementLevel WHERE kind = ? ORDER BY rank", arguments: [kind])
                .map { EngagementLevel(kind: kind, rank: $0[0], name: $0[1]) }
        }
    }

    // MARK: Creating and editing

    public func create(_ kind: RecordKind, name: String) throws -> Record {
        guard let name = Self.cleaned(name) else { throw RecordError.emptyName }
        let id = UUID().uuidString
        return try database.pool.write { db in
            try db.execute(
                sql: "INSERT INTO record (id, kind, name, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?)",
                arguments: [id, kind, name, timestamp, timestamp])
            return try Self.fetchRecord(db, id: id)!
        }
    }

    /// Sets a text, date or status field. Blank text clears it.
    public func setText(_ value: String?, of field: RecordField, for ids: [String]) throws {
        let value = Self.cleaned(value)
        if field == .name, value == nil { throw RecordError.emptyName }
        try database.pool.write { db in
            for kind in try Self.kinds(db, ids) {
                try Self.check(value, of: field, for: kind)
            }
            try set(db, field.column!, to: value, for: ids)
        }
    }

    public func setNotes(_ notes: String, for id: String) throws {
        try database.pool.write { try set($0, "notes", to: notes, for: [id]) }
    }

    /// - Parameter rank: Negative for the orgs' adversarial ladder. Nil for no level.
    public func setEngagement(_ rank: Int?, for ids: [String]) throws {
        try database.pool.write { db in
            for kind in try Self.kinds(db, ids) {
                guard RecordField.fields(for: kind).contains(.engagement) else { throw RecordError.fieldDoesNotApply }
                let sql = "SELECT EXISTS (SELECT 1 FROM engagementLevel WHERE kind = ? AND rank = ?)"
                if let rank, try Bool.fetchOne(db, sql: sql, arguments: [kind, rank]) != true {
                    throw RecordError.unknownLevel
                }
            }
            try set(db, "engagementRank", to: rank, for: ids)
        }
    }

    // MARK: Archiving and deleting

    public func archive(_ ids: [String]) throws {
        try database.pool.write { db in
            try db.execute(
                sql: "UPDATE record SET archivedAt = ?, updatedAt = ? WHERE id IN (SELECT value FROM json_each(?)) AND archivedAt IS NULL",
                arguments: [timestamp, timestamp, Self.json(ids)])
        }
    }

    public func restore(_ ids: [String]) throws {
        try database.pool.write { try set($0, "archivedAt", to: String?.none, for: ids) }
    }

    /// What deleting these records forever would take with them.
    public func deletionSummary(for ids: [String]) throws -> DeletionSummary {
        let list = Self.json(ids)
        return try database.pool.read { db in
            func count(_ table: String, _ columns: String...) throws -> Int {
                let condition = columns.map { "\($0) IN (SELECT value FROM json_each(:ids))" }.joined(separator: " OR ")
                return try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table) WHERE \(condition)", arguments: ["ids": list]) ?? 0
            }
            return DeletionSummary(
                records: try count("record", "id"),
                links: try count("link", "fromId", "toId"),
                stances: try count("stance", "recordId", "issueId"),
                customValues: try count("fieldValue", "recordId"),
                wikiLinks: try count("wikiLink", "recordId"),
                interactions: try Row
                    .fetchAll(db, sql: "SELECT summary, occurredAt FROM interaction WHERE \(Self.onlyTheirs) ORDER BY occurredAt DESC", arguments: ["ids": list])
                    .map { .init(summary: $0[0], occurredAt: $0[1]) })
        }
    }

    public func deleteForever(_ ids: [String]) throws {
        let list = Self.json(ids)
        try database.pool.write { db in
            let active = "SELECT EXISTS (SELECT 1 FROM record WHERE id IN (SELECT value FROM json_each(?)) AND archivedAt IS NULL)"
            if try Bool.fetchOne(db, sql: active, arguments: [list]) == true { throw RecordError.notArchived }
            try db.execute(sql: "DELETE FROM interaction WHERE \(Self.onlyTheirs)", arguments: ["ids": list])
            // Links, stances, custom values, tags and wiki links go along through their foreign keys.
            try db.execute(sql: "DELETE FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [list])
        }
    }

    /// Interactions that had at least one of these records in them, and nobody else.
    private static let onlyTheirs = """
        id IN (SELECT interactionId FROM interactionParticipant WHERE recordId IN (SELECT value FROM json_each(:ids)))
        AND id NOT IN (SELECT interactionId FROM interactionParticipant WHERE recordId NOT IN (SELECT value FROM json_each(:ids)))
        """

    // MARK: Helpers

    /// Trims the text. Nil if nothing is left.
    static func cleaned(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    static func json(_ ids: [String]) -> String {
        String(decoding: try! JSONEncoder().encode(ids), as: UTF8.self)
    }

    private static func kinds(_ db: Database, _ ids: [String]) throws -> [RecordKind] {
        try RecordKind.fetchAll(
            db, sql: "SELECT DISTINCT kind FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [json(ids)])
    }

    private static func check(_ value: String?, of field: RecordField, for kind: RecordKind) throws {
        guard RecordField.fields(for: kind).contains(field) else { throw RecordError.fieldDoesNotApply }
        switch field.style(for: kind) {
        case .text: break
        case .date: if let value, !Timestamp.isDay(value) { throw RecordError.invalidValue }
        case .dateTime: if let value, Timestamp.date(from: value) == nil { throw RecordError.invalidValue }
        case .choice where field == .status: if let value, !statuses.contains(value) { throw RecordError.invalidValue }
        case .choice, .tags, .readOnly: throw RecordError.fieldDoesNotApply
        }
    }

    /// Writes one column. Records that already have this value are left alone, so `updatedAt` only moves for real changes.
    private func set(_ db: Database, _ column: String, to value: (any DatabaseValueConvertible)?, for ids: [String]) throws {
        try db.execute(
            sql: "UPDATE record SET \(column) = ?, updatedAt = ? WHERE id IN (SELECT value FROM json_each(?)) AND \(column) IS NOT ?",
            arguments: [value, timestamp, Self.json(ids), value])
    }
}
