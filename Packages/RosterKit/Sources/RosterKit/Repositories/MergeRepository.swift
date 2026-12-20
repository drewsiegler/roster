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

    /// Moves everything to the kept record and puts the others in the Archive, with their own fields as they were.
    @discardableResult
    public func merge(_ merge: Merge) throws -> RowsChange {
        try database.pool.write { try MergeWork(merge, $0).change(at: now(), $0).apply($0) }
    }
}
