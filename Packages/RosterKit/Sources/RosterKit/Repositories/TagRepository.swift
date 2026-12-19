import Foundation
import GRDB

public enum TagError: Error, Equatable {
    case emptyName, nameTaken
}

/// Reads and changes tags. Every change gives back the change that undoes it.
public struct TagRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    /// Every tag in alphabetical order, now and after every change. Ends when Roster locks.
    public func observeTags() -> AsyncThrowingStream<[TagUse], any Error> {
        database.observe(["tag", "recordTag", "record"]) { db in
            try Row.fetchAll(db, sql: """
                SELECT tag.id, tag.name, tag.color, count(record.id) FROM tag
                LEFT JOIN recordTag ON recordTag.tagId = tag.id
                LEFT JOIN record ON record.id = recordTag.recordId AND record.archivedAt IS NULL
                GROUP BY tag.id ORDER BY tag.name COLLATE \(DatabaseCollation.localizedStandardCompare.name)
                """)
                .map { TagUse(tag: Tag(id: $0[0], name: $0[1], color: $0[2]), count: $0[3]) }
        }
    }

    // MARK: Tags on records

    /// Adds tags to records, and makes the ones that don't exist yet.
    @discardableResult
    public func add(_ names: [String], to ids: [String]) throws -> TagChange {
        let names = Tag.names(in: names.joined(separator: ","))
        guard !names.isEmpty else { throw TagError.emptyName }
        return try database.pool.write { db in
            var change = TagChange()
            for tag in try Self.tags(named: names, making: &change.creating, db) {
                change.adding.formUnion(ids.map { .init(recordID: $0, tagID: tag.id) })
            }
            return try apply(change, db)
        }
    }

    /// Gives a record exactly these tags, and makes the ones that don't exist yet.
    @discardableResult
    public func setTags(_ names: [String], of recordID: String) throws -> TagChange {
        let names = Tag.names(in: names.joined(separator: ","))
        return try database.pool.write { db in
            var change = TagChange()
            let wanted = Set(try Self.tags(named: names, making: &change.creating, db).map(\.id))
            let current = Set(try String.fetchAll(db, sql: "SELECT tagId FROM recordTag WHERE recordId = ?", arguments: [recordID]))
            change.adding = Set(wanted.subtracting(current).map { .init(recordID: recordID, tagID: $0) })
            change.removing = Set(current.subtracting(wanted).map { .init(recordID: recordID, tagID: $0) })
            return try apply(change, db)
        }
    }

    // MARK: The tags themselves

    @discardableResult
    public func rename(_ tagID: String, to name: String) throws -> TagNameChange {
        let name = Tag.names(in: name).joined(separator: " ")
        guard !name.isEmpty else { throw TagError.emptyName }
        return try database.pool.write { db in
            let old = try String.fetchOne(db, sql: "SELECT name FROM tag WHERE id = ?", arguments: [tagID])
            guard let old, old != name else { return TagNameChange(tagID: tagID) }
            if let taken = try Self.tag(named: name, db), taken.id != tagID { throw TagError.nameTaken }
            try db.execute(sql: "UPDATE tag SET name = ? WHERE id = ?", arguments: [name, tagID])
            return TagNameChange(tagID: tagID, name: old)
        }
    }

    /// Takes a tag off every record and deletes it. The records stay.
    @discardableResult
    public func delete(_ tagID: String) throws -> TagChange {
        try database.pool.write { db in
            guard let tag = try Self.tag(id: tagID, db) else { return TagChange() }
            let records = try String.fetchAll(db, sql: "SELECT recordId FROM recordTag WHERE tagId = ?", arguments: [tagID])
            let uses = Set(records.map { TagChange.Use(recordID: $0, tagID: tagID) })
            return try apply(TagChange(deleting: [tag], removing: uses, isTidying: true), db)
        }
    }

    // MARK: Helpers

    /// Runs a change that another call gave back.
    func apply(_ change: TagChange) throws -> TagChange {
        try database.pool.write { try apply(change, $0) }
    }

    private func apply(_ change: TagChange, _ db: Database) throws -> TagChange {
        var undo = TagChange(isTidying: change.isTidying)
        // A tag that was deleted may have been made again since, with another ID.
        var sameName: [String: String] = [:]
        for tag in change.creating {
            if let existing = try Self.tag(id: tag.id, db) ?? Self.tag(named: tag.name, db) {
                sameName[tag.id] = existing.id
            } else {
                try db.execute(sql: "INSERT INTO tag (id, name, color) VALUES (?, ?, ?)", arguments: [tag.id, tag.name, tag.color])
                undo.deleting.append(tag)
            }
        }
        for use in change.adding {
            let tagID = sameName[use.tagID] ?? use.tagID
            // Skips a record or a tag that's gone.
            try db.execute(
                sql: "INSERT OR IGNORE INTO recordTag (recordId, tagId) SELECT record.id, tag.id FROM record, tag WHERE record.id = ? AND tag.id = ?",
                arguments: [use.recordID, tagID])
            if db.changesCount > 0 { undo.removing.insert(.init(recordID: use.recordID, tagID: tagID)) }
        }
        for use in change.removing {
            try db.execute(sql: "DELETE FROM recordTag WHERE recordId = ? AND tagId = ?", arguments: [use.recordID, use.tagID])
            if db.changesCount > 0 { undo.adding.insert(use) }
        }
        for tag in change.deleting where try Self.deleteIfUnused(tag, db) { undo.creating.append(tag) }
        if !change.isTidying {
            // Nothing got the new tag, because its records are gone.
            for tag in undo.deleting where try Self.deleteIfUnused(tag, db) { undo.deleting.removeAll { $0.id == tag.id } }
            try db.execute(
                sql: "UPDATE record SET updatedAt = ? WHERE id IN (SELECT value FROM json_each(?))",
                arguments: [Timestamp.string(from: now()), RecordRepository.json(Array(undo.recordIDs))])
        }
        return undo
    }

    private static func deleteIfUnused(_ tag: Tag, _ db: Database) throws -> Bool {
        try db.execute(sql: "DELETE FROM tag WHERE id = ? AND NOT EXISTS (SELECT 1 FROM recordTag WHERE tagId = tag.id)", arguments: [tag.id])
        return db.changesCount > 0
    }

    /// - Parameter new: Gets the tags that don't exist yet.
    private static func tags(named names: [String], making new: inout [Tag], _ db: Database) throws -> [Tag] {
        try names.map { name in
            if let tag = try tag(named: name, db) { return tag }
            let tag = Tag(id: UUID().uuidString, name: name)
            new.append(tag)
            return tag
        }
    }

    private static func tag(id: String, _ db: Database) throws -> Tag? {
        try tag("id = ?", id, db)
    }

    /// SQLite's own way of ignoring capitals only knows English letters.
    private static func tag(named name: String, _ db: Database) throws -> Tag? {
        try tag("name = ? COLLATE \(DatabaseCollation.localizedCaseInsensitiveCompare.name)", name, db)
    }

    private static func tag(_ condition: String, _ value: String, _ db: Database) throws -> Tag? {
        try Row.fetchOne(db, sql: "SELECT id, name, color FROM tag WHERE \(condition)", arguments: [value])
            .map { Tag(id: $0[0], name: $0[1], color: $0[2]) }
    }
}
