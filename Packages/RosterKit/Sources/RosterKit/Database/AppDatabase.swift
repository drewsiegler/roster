import Foundation
import GRDB

/// The encrypted database. The app holds one of these while it's unlocked and closes it on lock.
public final class AppDatabase: Sendable {
    let pool: DatabasePool

    /// Opens the database at `url`, creating it if there isn't one yet, and brings its tables up to date.
    ///
    /// Throws a `DatabaseError` with the code `SQLITE_NOTADB` if the file exists and `key` is not its key.
    public init(url: URL, key: DatabaseKey) throws {
        pool = try DatabasePool(
            path: url.path(percentEncoded: false),
            configuration: .encrypted(with: key)
        )
        try DatabaseMigrator.roster.migrate(pool)
    }

    /// Waits for running queries, moves the WAL into the main file, and closes every connection.
    ///
    /// Don't call `pool.interrupt()` first. It also cancels the WAL step.
    public func close() throws {
        try pool.close()
    }

    /// The SQLCipher version, or nil if the wrong SQLite is linked.
    public func cipherVersion() throws -> String? {
        try pool.read { try String.fetchOne($0, sql: "PRAGMA cipher_version") }
    }
}
