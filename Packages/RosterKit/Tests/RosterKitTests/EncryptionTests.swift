import Foundation
import GRDB
import Testing
@testable import RosterKit

/// Proof that data on disk is encrypted. These tests stay in the suite permanently (CLAUDE.md).
struct EncryptionTests {
    private static let plaintextHeader = Data("SQLite format 3".utf8)
    private static let marker = "FAKE-MARKER-tangerine-umbrella-4471"

    private let directory: TemporaryDirectory
    private let key: DatabaseKey

    init() throws {
        directory = try TemporaryDirectory()
        key = try DatabaseKey(bytes: (0..<32).map { UInt8($0) })
    }

    private func openWithMarker() throws -> AppDatabase {
        let database = try AppDatabase(url: directory.databaseURL, key: key)
        try database.pool.write { db in
            try db.execute(sql: "CREATE TABLE sample (body TEXT NOT NULL)")
            try db.execute(sql: "INSERT INTO sample (body) VALUES (?)", arguments: [Self.marker])
        }
        return database
    }

    @Test func usesSQLCipher() throws {
        let database = try AppDatabase(url: directory.databaseURL, key: key)
        let version = try #require(try database.cipherVersion())
        #expect(version.hasPrefix("4."))
    }

    @Test func fileDoesNotStartWithThePlaintextHeader() throws {
        try openWithMarker().close()
        let file = try Data(contentsOf: directory.databaseURL)
        #expect(file.count > 4096)
        #expect(!file.starts(with: Self.plaintextHeader))
    }

    @Test func markerIsNotReadableInTheWALWhileOpen() throws {
        let database = try openWithMarker()
        let files = try directory.files()
        let wal = try #require(files["test.sqlite-wal"])
        #expect(!wal.isEmpty)
        for (name, contents) in files {
            #expect(contents.range(of: Data(Self.marker.utf8)) == nil, "marker found in \(name)")
        }
        try database.close()
    }

    @Test func markerIsNotReadableInTheFileAfterClosing() throws {
        try openWithMarker().close()
        for (name, contents) in try directory.files() {
            #expect(contents.range(of: Data(Self.marker.utf8)) == nil, "marker found in \(name)")
        }
    }

    /// Control: the search above does find the marker when a database isn't encrypted.
    @Test func markerIsReadableInAnUnencryptedDatabase() throws {
        let queue = try DatabaseQueue(path: directory.databaseURL.path(percentEncoded: false))
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE sample (body TEXT NOT NULL)")
            try db.execute(sql: "INSERT INTO sample (body) VALUES (?)", arguments: [Self.marker])
        }
        try queue.close()
        let file = try Data(contentsOf: directory.databaseURL)
        #expect(file.starts(with: Self.plaintextHeader))
        #expect(file.range(of: Data(Self.marker.utf8)) != nil)
    }

    @Test func reopensWithTheRightKey() throws {
        try openWithMarker().close()
        let database = try AppDatabase(url: directory.databaseURL, key: key)
        let body = try database.pool.read { try String.fetchOne($0, sql: "SELECT body FROM sample") }
        #expect(body == Self.marker)
    }

    @Test func doesNotOpenWithoutAKey() throws {
        try openWithMarker().close()
        let error = #expect(throws: DatabaseError.self) {
            let queue = try DatabaseQueue(path: directory.databaseURL.path(percentEncoded: false))
            _ = try queue.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM sqlite_master") }
        }
        #expect(error?.resultCode == .SQLITE_NOTADB)
    }

    @Test func doesNotOpenWithTheWrongKey() throws {
        try openWithMarker().close()
        let wrongKey = try DatabaseKey(bytes: [UInt8](repeating: 0xAB, count: 32))
        let error = #expect(throws: DatabaseError.self) {
            try AppDatabase(url: directory.databaseURL, key: wrongKey)
        }
        #expect(error?.resultCode == .SQLITE_NOTADB)
    }
}
