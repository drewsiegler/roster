import Foundation
import GRDB
import Testing
@testable import RosterKit

struct DatabaseConfigurationTests {
    private let directory: TemporaryDirectory
    private let database: AppDatabase

    init() throws {
        directory = try TemporaryDirectory()
        database = try AppDatabase(
            url: directory.databaseURL,
            key: DatabaseKey(bytes: [UInt8](repeating: 0x42, count: 32))
        )
    }

    @Test func memorySecurityIsOnForWritersAndReaders() throws {
        let sql = "PRAGMA cipher_memory_security"
        #expect(try database.pool.write { try Int.fetchOne($0, sql: sql) } == 1)
        #expect(try database.pool.read { try Int.fetchOne($0, sql: sql) } == 1)
    }

    @Test func foreignKeysAreEnforced() throws {
        let error = #expect(throws: DatabaseError.self) {
            try database.pool.write { db in
                try db.execute(sql: "CREATE TABLE parent (id TEXT PRIMARY KEY)")
                try db.execute(sql: "CREATE TABLE child (parentId TEXT NOT NULL REFERENCES parent(id))")
                try db.execute(sql: "INSERT INTO child (parentId) VALUES ('missing')")
            }
        }
        #expect(error?.extendedResultCode == .SQLITE_CONSTRAINT_FOREIGNKEY)
    }

    /// SQLite can spill sorts and temporary tables to plain temp files. SQLCipher must be built not to.
    @Test func temporaryDataStaysInMemory() throws {
        let options = try database.pool.read { try String.fetchAll($0, sql: "PRAGMA compile_options") }
        #expect(options.contains("TEMP_STORE=2") || options.contains("TEMP_STORE=3"))
    }

    @Test func fullTextSearchIsAvailable() throws {
        let hits = try database.pool.write { db in
            try db.execute(sql: "CREATE VIRTUAL TABLE note USING fts5(body)")
            try db.execute(sql: "INSERT INTO note (body) VALUES ('brings tangerines to meetings')")
            return try Int.fetchOne(db, sql: "SELECT count(*) FROM note WHERE note MATCH 'tangerines'")
        }
        #expect(hits == 1)
    }
}
