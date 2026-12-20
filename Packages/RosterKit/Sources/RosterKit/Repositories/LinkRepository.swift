import Foundation
import GRDB

public enum LinkError: Error, Equatable {
    /// The link type isn't for records of these kinds.
    case labelDoesNotFit
    /// The two records already have a current link of this type.
    case alreadyLinked
    case invalidDate, endsBeforeItStarts, emptyName
    /// Another link type already reads like this.
    case nameTaken
    /// Both sides read the same, so two records could be linked twice, once from each side.
    case sameFromBothSides
    /// Link types that can't be deleted.
    case builtInType, typeInUse
}

/// Reads and changes links. Every change gives back the change that undoes it.
public struct LinkRepository: Sendable {
    let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    // MARK: Reading

    /// A record's links, in the order of their types and then by name.
    public func links(of id: String) throws -> [RecordLink] {
        try database.pool.read { try Self.fetchLinks($0, of: id) }
    }

    /// A record's links now, and after every change to them, to the records at the other end or to the link types.
    public func observeLinks(of id: String) -> AsyncThrowingStream<[RecordLink], any Error> {
        database.observe(["link", "linkType", "record", "recordTag", "tag"]) { try Self.fetchLinks($0, of: id) }
    }

    /// Every link type, in order, hidden ones included.
    public func types() throws -> [LinkType] {
        try database.pool.read(Self.fetchTypes)
    }

    /// How many of these records already have a current link like this to a record.
    public func alreadyLinked(_ ids: [String], to id: String, as label: LinkLabel) throws -> Int {
        try database.pool.read { db in
            let isSymmetric = try Self.type(label.typeID, db)?.isSymmetric ?? false
            return try Set(ids).count {
                let (from, to) = label.isForward ? ($0, id) : (id, $0)
                return try isLinked(from, label.typeID, to, isSymmetric: isSymmetric, db)
            }
        }
    }

    // MARK: Changing

    /// Links records to another one. Records that already have this link, and the other record itself, are left alone.
    @discardableResult
    public func link(_ ids: [String], to target: LinkTarget, as label: LinkLabel, _ details: LinkDetails = LinkDetails()) throws -> LinkChange {
        let details = try Self.checked(details)
        if case .new(_, let name) = target, RecordRepository.cleaned(name) == nil { throw LinkError.emptyName }
        return try database.pool.write { db in
            let found = Dictionary(uniqueKeysWithValues: try Row
                .fetchAll(db, sql: "SELECT id, kind FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [RecordRepository.json(ids)])
                .map { ($0[0] as String, $0[1] as RecordKind) })
            var seen: Set<String> = []
            let sources = ids.filter { found[$0] != nil && target != .record($0) && seen.insert($0).inserted }
            guard !sources.isEmpty else { return LinkChange() }

            let kind: RecordKind? = switch target {
            case .record(let id): try RecordKind.fetchOne(db, sql: "SELECT kind FROM record WHERE id = ?", arguments: [id])
            case .new(let kind, _): kind
            }
            guard let kind, let type = try Self.type(label.typeID, db),
                  type.fits(Set(sources.compactMap { found[$0] }), kind, isForward: label.isForward) else { throw LinkError.labelDoesNotFit }

            let timestamp = Timestamp.string(from: now())
            let targetID: String
            switch target {
            case .record(let id): targetID = id
            case .new(let kind, let name):
                targetID = try RecordRepository.insert(kind, name: RecordRepository.cleaned(name)!, at: timestamp, db)
            }
            let links = sources.map {
                LinkChange.Link(
                    id: UUID().uuidString, fromID: label.isForward ? $0 : targetID, typeID: type.id, toID: label.isForward ? targetID : $0,
                    details: details, createdAt: timestamp)
            }
            return try apply(LinkChange(adding: links), db)
        }
    }

    @discardableResult
    public func update(_ linkID: String, to details: LinkDetails) throws -> LinkChange {
        let details = try Self.checked(details)
        return try database.pool.write { db in
            guard var link = try Self.link(linkID, db), link.details != details else { return LinkChange() }
            link.details = details
            let undo = try apply(LinkChange(editing: [link]), db)
            // The only other reason to skip it is that the link is gone, and it was just read.
            if undo.isEmpty { throw LinkError.alreadyLinked }
            return undo
        }
    }

    @discardableResult
    public func remove(_ linkIDs: [String]) throws -> LinkChange {
        try database.pool.write { db in
            try apply(LinkChange(removing: linkIDs.compactMap { try Self.link($0, db) }), db)
        }
    }

    /// Runs a change that another call gave back.
    func apply(_ change: LinkChange) throws -> LinkChange {
        try database.pool.write { try apply(change, $0) }
    }

    /// Skips whatever can't be done any more, because a record or a type is gone, or would make the same link twice.
    func apply(_ change: LinkChange, _ db: Database) throws -> LinkChange {
        var undo = LinkChange()
        for link in change.removing {
            guard let old = try Self.link(link.id, db) else { continue }
            try db.execute(sql: "DELETE FROM link WHERE id = ?", arguments: [link.id])
            undo.adding.append(old)
        }
        for link in change.editing {
            guard let old = try Self.link(link.id, db), try !wouldDouble(link, db) else { continue }
            let details = link.details
            try db.execute(
                sql: "UPDATE link SET role = ?, startedOn = ?, endedOn = ?, note = ?, isCurrent = ? WHERE id = ?",
                arguments: [details.role, details.startedOn, details.endedOn, details.note, details.isCurrent, link.id])
            undo.editing.append(old)
        }
        for link in change.adding where try !wouldDouble(link, db) {
            let details = link.details
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO link (id, fromId, typeId, toId, role, startedOn, endedOn, note, isCurrent, createdAt)
                    SELECT ?, a.id, linkType.id, b.id, ?, ?, ?, ?, ?, ? FROM record a, linkType, record b
                    WHERE a.id = ? AND linkType.id = ? AND b.id = ?
                    """,
                arguments: [
                    link.id, details.role, details.startedOn, details.endedOn, details.note, details.isCurrent, link.createdAt,
                    link.fromID, link.typeID, link.toID,
                ])
            if db.changesCount > 0 { undo.removing.append(link) }
        }
        try db.execute(
            sql: "UPDATE record SET updatedAt = ? WHERE id IN (SELECT value FROM json_each(?))",
            arguments: [Timestamp.string(from: now()), RecordRepository.json(Array(undo.recordIDs))])
        return undo
    }

    // MARK: Helpers

    private var today: String { Timestamp.day(from: now()) }

    private func wouldDouble(_ link: LinkChange.Link, _ db: Database) throws -> Bool {
        let details = link.details
        guard details.isCurrent, details.endedOn.map({ $0 >= today }) ?? true else { return false }
        let isSymmetric = try Self.type(link.typeID, db)?.isSymmetric ?? false
        return try isLinked(link.fromID, link.typeID, link.toID, isSymmetric: isSymmetric, except: link.id, db)
    }

    /// True if there's a current link like this.
    private func isLinked(_ from: String, _ typeID: String, _ to: String, isSymmetric: Bool, except id: String = "", _ db: Database) throws -> Bool {
        // The plus signs keep SQLite from looking through every link of a type, or every link of an org with thousands.
        let sql = """
            SELECT EXISTS (SELECT 1 FROM link WHERE fromId = ? AND +toId = ? AND +typeId = ? AND id <> ?
            AND isCurrent = 1 AND (endedOn IS NULL OR endedOn >= ?))
            """
        func exists(_ from: String, _ to: String) throws -> Bool {
            try Bool.fetchOne(db.cachedStatement(sql: sql), arguments: [from, to, typeID, id, today]) ?? false
        }
        if try exists(from, to) { return true }
        return try isSymmetric && exists(to, from)
    }

    private static func checked(_ details: LinkDetails) throws -> LinkDetails {
        let checked = details.tidied
        for day in [checked.startedOn, checked.endedOn].compactMap(\.self) where !Timestamp.isDay(day) { throw LinkError.invalidDate }
        if let start = checked.startedOn, let end = checked.endedOn, end < start { throw LinkError.endsBeforeItStarts }
        return checked
    }

    private static func fetchLinks(_ db: Database, of id: String) throws -> [RecordLink] {
        let sql = """
            SELECT \(RecordMatch.columns(of: "other")), l.id, l.role, l.startedOn, l.endedOn, l.note, l.isCurrent, l.isForward,
              \(typeColumns)
            FROM (
              SELECT *, toId AS otherId, 1 AS isForward FROM link WHERE fromId = :id
              UNION ALL SELECT *, fromId, 0 FROM link WHERE toId = :id
            ) l
            JOIN linkType ON linkType.id = l.typeId JOIN record other ON other.id = l.otherId
            ORDER BY linkType.sortOrder, linkType.id, l.isForward OR linkType.symmetric DESC,
              ifnull(other.sortName, other.name) COLLATE \(DatabaseCollation.localizedStandardCompare.name), l.startedOn, l.createdAt, l.id
            """
        let start = RecordMatch.columnCount
        return try Row.fetchAll(db, sql: sql, arguments: ["id": id]).map { row in
            RecordLink(
                id: row[start], label: type(row, startingAt: start + 7).label(isForward: row[start + 6]), other: RecordMatch(row: row),
                details: LinkDetails(
                    role: row[start + 1], startedOn: row[start + 2], endedOn: row[start + 3], note: row[start + 4], isCurrent: row[start + 5]))
        }
    }

    private static let linkColumns = "id, fromId, typeId, toId, role, startedOn, endedOn, note, isCurrent, createdAt"

    private static func link(_ row: Row) -> LinkChange.Link {
        LinkChange.Link(
            id: row[0], fromID: row[1], typeID: row[2], toID: row[3],
            details: LinkDetails(role: row[4], startedOn: row[5], endedOn: row[6], note: row[7], isCurrent: row[8]), createdAt: row[9])
    }

    private static func link(_ id: String, _ db: Database) throws -> LinkChange.Link? {
        try Row.fetchOne(db, sql: "SELECT \(linkColumns) FROM link WHERE id = ?", arguments: [id]).map(link)
    }

    /// Every link to or from any of these records, the oldest first.
    static func links(ofAny ids: [String], _ db: Database) throws -> [LinkChange.Link] {
        let sql = """
            SELECT \(linkColumns) FROM link WHERE fromId IN (SELECT value FROM json_each(:ids)) OR toId IN (SELECT value FROM json_each(:ids))
            ORDER BY createdAt, rowid
            """
        return try Row.fetchAll(db, sql: sql, arguments: ["ids": RecordRepository.json(ids)]).map(link)
    }

    // MARK: Types

    static let typeColumns = """
        linkType.id, linkType.name, linkType.inverseName, linkType.symmetric, linkType.fromKinds, linkType.toKinds, \
        linkType.builtIn, linkType.hidden
        """

    static func type(_ id: String, _ db: Database) throws -> LinkType? {
        try Row.fetchOne(db, sql: "SELECT \(typeColumns) FROM linkType WHERE id = ?", arguments: [id]).map(Self.type)
    }

    static func type(_ row: Row) -> LinkType { type(row, startingAt: 0) }

    private static func type(_ row: Row, startingAt index: Int) -> LinkType {
        func kinds(_ text: String?) -> Set<RecordKind>? {
            text.map { Set($0.split(separator: ",").compactMap { RecordKind(rawValue: String($0)) }) }
        }
        return LinkType(
            id: row[index], name: row[index + 1], inverseName: row[index + 2], isSymmetric: row[index + 3],
            fromKinds: kinds(row[index + 4]), toKinds: kinds(row[index + 5]), isBuiltIn: row[index + 6], isHidden: row[index + 7])
    }
}
