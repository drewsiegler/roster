import Foundation
import GRDB
import Synchronization

/// The encrypted database. The app holds one of these while it's unlocked and closes it on lock.
public final class AppDatabase: Sendable {
    let pool: DatabasePool
    private let observers = Mutex(Observers())

    private struct Observers {
        var isClosed = false
        var ending: [UUID: @Sendable () -> Void] = [:]
    }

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

    /// Ends every observation, waits for running queries, moves the WAL into the main file, and closes every connection.
    ///
    /// Don't call `pool.interrupt()` first. It also cancels the WAL step.
    public func close() throws {
        let endings = observers.withLock { observers in
            observers.isClosed = true
            defer { observers.ending = [:] }
            return observers.ending.values
        }
        for end in endings { end() }
        // GRDB closes its read-only connections last, and those can't move the WAL. If this fails, nothing is lost:
        // the WAL is encrypted too, and the next unlock reads it.
        try? pool.barrierWriteWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        try pool.close()
    }

    /// Fetches now and after every change to `tables`. The stream ends when the database closes.
    ///
    /// Values that arrive faster than they're read are skipped, except the newest.
    func observe<Value: Equatable & Sendable>(
        _ tables: [String], fetch: @escaping @Sendable (Database) throws -> Value
    ) -> AsyncThrowingStream<Value, any Error> {
        let (stream, continuation) = AsyncThrowingStream<Value, any Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        // Serial, so values can't arrive out of order.
        let queue = DispatchQueue(label: "io.github.drewsiegler.roster.observation", qos: .userInitiated)
        let observation = ValueObservation.tracking(regions: tables.map { Table($0) }, fetch: fetch).removeDuplicates()
        let started = observers.withLock { observers in
            guard !observers.isClosed else { return false }
            let cancellable = observation.start(
                in: pool, scheduling: .async(onQueue: queue),
                onError: { continuation.finish(throwing: $0) },
                onChange: { continuation.yield($0) })
            observers.ending[id] = {
                cancellable.cancel()
                continuation.finish()
            }
            return true
        }
        guard started else {
            continuation.finish()
            return stream
        }
        // When the reader stops listening, the observation stops too.
        continuation.onTermination = { [weak self] _ in
            self?.observers.withLock { $0.ending.removeValue(forKey: id) }?()
        }
        return stream
    }

    /// How many records there are, archived ones included.
    public func recordCount() throws -> Int {
        try pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM record") ?? 0 }
    }

    /// Goes up whenever anything is added, changed or deleted. It starts over each time the database is opened.
    var changeCount: Int { pool.writeWithoutTransaction { $0.totalChangesCount } }

    /// Fills the search index again from the records, custom fields and interactions.
    public func rebuildSearchIndex() throws {
        try pool.write { try $0.execute(sql: SearchIndex.rebuild) }
    }

    /// The SQLCipher version, or nil if the wrong SQLite is linked.
    public func cipherVersion() throws -> String? {
        try pool.read { try String.fetchOne($0, sql: "PRAGMA cipher_version") }
    }
}
