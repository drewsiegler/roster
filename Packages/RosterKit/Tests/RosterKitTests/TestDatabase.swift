import Foundation
import GRDB
import Synchronization
@testable import RosterKit

/// An open database in a temporary directory, with a clock the test controls.
final class TestDatabase {
    static let key = [UInt8](repeating: 0x42, count: 32)

    private let directory: TemporaryDirectory
    private let clock = Clock()
    let database: AppDatabase

    final class Clock: Sendable {
        private let date = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        func now() -> Date { date.withLock { $0 } }
        func advance() { date.withLock { $0 += 60 } }
    }

    init() throws {
        directory = try TemporaryDirectory()
        database = try AppDatabase(url: directory.databaseURL, key: DatabaseKey(bytes: Self.key))
    }

    var records: RecordRepository { RecordRepository(database, now: clock.now) }
    var tags: TagRepository { TagRepository(database, now: clock.now) }
    var links: LinkRepository { LinkRepository(database, now: clock.now) }
    /// The clock starts at midnight in California, as January 15, 2027 begins.
    var interactions: InteractionRepository { InteractionRepository(database, now: clock.now, zone: Self.california) }
    var fields: FieldRepository { FieldRepository(database, now: clock.now) }
    var stances: StanceRepository { StanceRepository(database, now: clock.now, zone: Self.california) }
    var drafts: DraftRepository { DraftRepository(database) }
    var merges: MergeRepository { MergeRepository(database, now: clock.now) }
    /// Dates as they're written in the US, in California.
    var imports: ImportRepository { ImportRepository(database, now: clock.now, locale: Locale(identifier: "en_US"), zone: Self.california) }
    var wiki: WikiRepository { WikiRepository(database, now: clock.now) }
    var exports: ExportRepository { ExportRepository(database, now: clock.now) }
    var now: Date { clock.now() }
    static let california = TimeZone(identifier: "America/Los_Angeles")!

    func advanceClock() { clock.advance() }

    func execute(_ sql: String, _ arguments: StatementArguments = []) throws {
        try database.pool.write { try $0.execute(sql: sql, arguments: arguments) }
    }

    func count(_ table: String) throws -> Int {
        try database.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM \(table)") } ?? 0
    }

    func strings(_ sql: String) throws -> [String] {
        try database.pool.read { try String.fetchAll($0, sql: sql) }
    }

    /// Adds an interaction without a repository. Returns its ID.
    @discardableResult
    func addInteraction(_ summary: String, body: String = "", with ids: [String]) throws -> String {
        let id = UUID().uuidString
        try execute(
            "INSERT INTO interaction (id, type, occurredAt, summary, body, createdAt, updatedAt) VALUES (?, 'call', '2026-12-01T00:00:00.000Z', ?, ?, '', '')",
            [id, summary, body])
        for recordID in ids {
            try execute("INSERT INTO interactionParticipant VALUES (?, ?)", [id, recordID])
        }
        return id
    }
}
