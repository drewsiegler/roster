import Foundation
import GRDB

/// Makes several records into one. Only Drew starts a merge, and nothing else may call it.
public struct MergeRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    /// Keeps the record with the most filled in, or the oldest of those.
    public func suggested(_ ids: [String]) throws -> Merge {
        try database.pool.read { try MergeWork(Merge(ids: ids, kept: ids.first ?? ""), $0).suggested }
    }

    public func preview(_ merge: Merge) throws -> MergePreview {
        try database.pool.read { try MergeWork(merge, $0).preview($0) }
    }

    // MARK: Finding duplicates

    /// Records of a kind that may be the same, the surest first. The Archive and pairs kept apart are left out.
    public func duplicates(of kind: RecordKind) throws -> [DuplicateGroup] {
        try database.pool.read { db in
            // Sorting them all by name here took 40 ms for 10,000 people. Only the ones in a group get sorted.
            let sql = "SELECT id, name, email, phone, notes FROM record WHERE kind = ? AND archivedAt IS NULL ORDER BY rowid"
            let candidates = try Row.fetchAll(db, sql: sql, arguments: [kind]).map {
                DuplicateFinder.Candidate(id: $0[0], name: $0[1], email: $0[2], phone: $0[3], notes: $0[4])
            }
            let apart = Set(try Row.fetchAll(db, sql: "SELECT firstId, secondId FROM notDuplicate").map { DuplicateFinder.Pair($0[0], $0[1]) })
            return DuplicateFinder.groups(candidates, of: kind, apart: apart)
        }
    }

    /// Remembers that these records aren't the same, so they aren't offered together again.
    /// - Returns: What undoes it.
    @discardableResult
    public func keepApart(_ ids: [String]) throws -> RowsChange {
        let ids = Array(Set(ids))
        var change = RowsChange()
        for (offset, a) in ids.enumerated() {
            for b in ids[(offset + 1)...] {
                let pair = DuplicateFinder.Pair(a, b)
                change.adding[pair.key] = pair.values
            }
        }
        return try change.applied(to: database)
    }

    // MARK: Merging

    /// Moves everything to the kept record and puts the others in the Archive, with their own fields as they were.
    @discardableResult
    public func merge(_ merge: Merge) throws -> RowsChange {
        try database.pool.write { try MergeWork(merge, $0).change(at: now(), $0).apply($0) }
    }
}

extension DuplicateFinder.Pair {
    /// Its row in `notDuplicate`.
    var key: RowsChange.Key { .init(.notDuplicate, first, second) }
    var values: RowsChange.Values { ["firstId": first.databaseValue, "secondId": second.databaseValue] }
}
