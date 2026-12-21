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
        try database.pool.read { try EverythingFile.data($0, exportedAt: now()) }
    }
}
