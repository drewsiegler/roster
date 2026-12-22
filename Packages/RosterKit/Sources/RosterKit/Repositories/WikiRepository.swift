import Foundation
import GRDB

/// Which notes each record is linked to. The links are only here, in the encrypted database, and never in the vault.
/// Every change gives back the change that undoes it.
public struct WikiRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    /// A record's notes, by title.
    public func links(of recordID: String) throws -> [LinkedNote] {
        try database.pool.read { try Self.fetchLinks($0, of: recordID) }
    }

    /// A record's notes now, and after every change to them.
    public func observeLinks(of recordID: String) -> AsyncThrowingStream<[LinkedNote], any Error> {
        database.observe(["wikiLink"]) { try Self.fetchLinks($0, of: recordID) }
    }

    /// Links a record to a note. Nothing changes if it's linked already, whatever the vault was called then.
    @discardableResult
    public func link(_ recordID: String, to note: WikiNote, inVault name: String) throws -> RowsChange {
        try database.pool.write { db in
            guard try !Self.fetchLinks(db, of: recordID).contains(where: { $0.note == note }) else { return .none }
            var change = RowsChange()
            let id = UUID().uuidString
            change.adding[.init(.wikiLink, id)] = [
                "id": id.databaseValue, "recordId": recordID.databaseValue, "vaultName": name.databaseValue,
                "relativePath": note.relativePath.databaseValue, "createdAt": Timestamp.string(from: now()).databaseValue,
            ]
            return try change.apply(db)
        }
    }

    /// Points a link at another note, for one that was renamed or moved. If the record has that note already, the old link goes.
    @discardableResult
    public func relink(_ id: String, to note: WikiNote, inVault name: String) throws -> RowsChange {
        try database.pool.write { db in
            guard let recordID = try String.fetchOne(db, sql: "SELECT recordId FROM wikiLink WHERE id = ?", arguments: [id]) else { return .none }
            var change = RowsChange()
            if try Self.fetchLinks(db, of: recordID).contains(where: { $0.note == note && $0.id != id }) {
                change.removing = [.init(.wikiLink, id)]
            } else {
                change.editing[.init(.wikiLink, id)] = ["vaultName": name.databaseValue, "relativePath": note.relativePath.databaseValue]
            }
            return try change.apply(db)
        }
    }

    @discardableResult
    public func remove(_ id: String) throws -> RowsChange {
        var change = RowsChange()
        change.removing = [.init(.wikiLink, id)]
        return try change.applied(to: database)
    }

    private static func fetchLinks(_ db: Database, of recordID: String) throws -> [LinkedNote] {
        let sql = "SELECT id, vaultName, relativePath FROM wikiLink WHERE recordId = ? ORDER BY createdAt, id"
        let links = try Row.fetchAll(db, sql: sql, arguments: [recordID]).map { LinkedNote(id: $0[0], vaultName: $0[1], note: WikiNote($0[2])) }
        let places = Dictionary(links.map(\.note).sortedByTitle().enumerated().map { ($1, $0) }) { first, _ in first }
        return links.sorted { places[$0.note]! < places[$1.note]! }
    }
}
