import Foundation
import GRDB

/// What Drew exports. Every export is plaintext, so the app asks for Touch ID first.
public struct ExportRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = Date.init) {
        self.database = database
        self.now = now
    }

    /// Every row of every table, the Archive too, as JSON. Drafts, list layouts and the search tables are left out.
    public func everything() throws -> Data {
        try database.read { try EverythingFile.data($0, exportedAt: now()) }
    }

    /// Contact cards for the people among `ids`, in that order.
    public func cards(of ids: [String], includingNotes: Bool) throws -> Data {
        CardWriter.file(try people(ids), includingNotes: includingNotes)
    }

    /// Only what a card can have. The org is the first one they work at now, or else are a member of now, in the order their
    /// links show.
    func people(_ ids: [String]) throws -> [CardWriter.Person] {
        let sql = """
            SELECT record.name, record.sortName, record.email, record.phone, record.website, record.address, record.notes, org.name, job.role
            FROM json_each(:ids) AS asked
            JOIN record ON record.id = asked.value AND record.kind = 'person'
            LEFT JOIN link AS job ON job.id = (
              SELECT link.id FROM link JOIN record AS other ON other.id = link.toId
              WHERE link.fromId = record.id AND link.typeId IN (:worksAt, :memberOf)
                AND link.isCurrent = 1 AND (link.endedOn IS NULL OR link.endedOn >= :today)
              ORDER BY link.typeId = :worksAt DESC, ifnull(other.sortName, other.name) COLLATE \(DatabaseCollation.localizedStandardCompare.name),
                link.startedOn, link.createdAt, link.id
              LIMIT 1)
            LEFT JOIN record AS org ON org.id = job.toId
            ORDER BY asked.key
            """
        return try database.read { db in
            try Row.fetchAll(db, sql: sql, arguments: [
                "ids": RecordRepository.json(ids), "worksAt": BuiltInLinkType.worksAt.id, "memberOf": BuiltInLinkType.memberOf.id,
                "today": Timestamp.day(from: now()),
            ]).map { row in
                CardWriter.Person(
                    name: row[0], sortName: row[1], email: row[2], phone: row[3], website: row[4], address: row[5], org: row[7], role: row[8],
                    notes: row[6] ?? "")
            }
        }
    }
}
