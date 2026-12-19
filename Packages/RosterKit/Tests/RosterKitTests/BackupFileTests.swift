import Foundation
import GRDB
import Testing
@testable import RosterKit

struct BackupFileTests {
    private let directory: TemporaryDirectory
    private let key: DatabaseKey
    private var backupURL: URL { directory.url.appending(path: "roster-2026-12-19.rosterbackup") }

    init() throws {
        directory = try TemporaryDirectory()
        key = try DatabaseKey(bytes: TestDatabase.key)
    }

    private func openWithSamples(_ count: Int = 300) throws -> AppDatabase {
        let database = try AppDatabase(url: directory.databaseURL, key: key)
        try SampleData.generate(count: count, into: database)
        return database
    }

    @Test func aBackupHasEverything() throws {
        let database = try openWithSamples()
        try database.writeBackup(to: backupURL, key: key)
        let original = try database.everything()
        #expect(original.count > 10)
        #expect(original["record"]?.count == 300)
        #expect(try AppDatabase(url: backupURL, key: key).everything() == original)
        #expect(try BackupFile.check(backupURL, key: key) == BackupSummary(recordCount: 300))
    }

    @Test func aBackupIsEncrypted() throws {
        let marker = "FAKE-MARKER-tangerine-umbrella-4471"
        let database = try openWithSamples(1)
        try database.pool.write { try $0.execute(sql: "UPDATE record SET notes = ?", arguments: [marker]) }
        try database.writeBackup(to: backupURL, key: key)
        let bytes = try Data(contentsOf: backupURL)
        #expect(bytes.count > 4096)
        #expect(!bytes.starts(with: Data("SQLite format 3".utf8)))
        #expect(bytes.range(of: Data(marker.utf8)) == nil)
    }

    /// Outside the container, the sandbox only lets Roster touch the one file Drew picked.
    @Test func aBackupIsOneFile() throws {
        let database = try openWithSamples()
        let before = Set(try directory.files().keys)
        try database.writeBackup(to: backupURL, key: key)
        _ = try BackupFile.check(backupURL, key: key)
        #expect(Set(try directory.files().keys).subtracting(before) == [backupURL.lastPathComponent])
        let queue = try DatabaseQueue(path: backupURL.path(percentEncoded: false), configuration: .encrypted(with: key))
        #expect(try queue.read { try String.fetchOne($0, sql: "PRAGMA journal_mode") } == "delete")
    }

    @Test func changesStillInTheWALAreIncluded() throws {
        let database = try openWithSamples()
        try database.pool.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        try database.pool.write { try $0.execute(sql: "UPDATE record SET notes = 'just typed'") }
        #expect(try #require(directory.files()["test.sqlite-wal"]).isEmpty == false)
        try database.writeBackup(to: backupURL, key: key)
        let notes = try AppDatabase(url: backupURL, key: key).pool.read { try String.fetchAll($0, sql: "SELECT DISTINCT notes FROM record") }
        #expect(notes == ["just typed"])
    }

    /// Whichever page of the database goes bad, the good backup stays, or the new one has everything.
    /// SQLite copies damage near the end of the file as blanks, and reports no error.
    @Test func damageNeverReplacesAGoodBackup() throws {
        var database = try openWithSamples(20)
        try database.writeBackup(to: backupURL, key: key)
        let original = try database.everything()
        try database.close()
        let healthy = try Data(contentsOf: directory.databaseURL)
        let good = Data("the good backup".utf8)
        var refused = 0
        for page in 0..<healthy.count / 4096 {
            try healthy.write(to: directory.databaseURL)
            try DamagedPage.ruin(directory.databaseURL, page: page)
            try good.write(to: backupURL)
            // Some pages are needed just to open it.
            guard let damaged = try? AppDatabase(url: directory.databaseURL, key: key) else { continue }
            database = damaged
            if (try? database.writeBackup(to: backupURL, key: key)) == nil {
                refused += 1
                #expect(try Data(contentsOf: backupURL) == good, "page \(page)")
                #expect(try directory.files().keys.filter { $0.contains("unfinished") } == [], "page \(page)")
            } else {
                #expect(try AppDatabase(url: backupURL, key: key).everything() == original, "page \(page)")
            }
            try? database.close()
        }
        #expect(refused > healthy.count / 4096 / 2)
    }

    /// With a bad first page the database can't be opened, so this one goes bad while it's open. SQLite still has a good
    /// copy of that page, so the backup may work, but it has to be complete.
    @Test func damageWhileOpenNeverMakesABadBackup() throws {
        let database = try openWithSamples()
        let original = try database.everything()
        try database.writeBackup(to: backupURL, key: key)
        try DamagedPage.first.ruin(directory.databaseURL)
        try? database.writeBackup(to: backupURL, key: key)
        #expect(try AppDatabase(url: backupURL, key: key).everything() == original)
    }

    /// Whichever page goes bad, the check says so, unless nothing was on it.
    @Test func damageOnAnyPageIsNoticed() throws {
        let database = try AppDatabase(url: directory.databaseURL, key: key)
        try SampleData.generate(count: 20, into: database)
        try database.writeBackup(to: backupURL, key: key)
        let original = try database.everything()
        let pages = try Data(contentsOf: backupURL).count / 4096
        var noticed = 0
        for page in 0..<pages {
            let damaged = directory.url.appending(path: "damaged-\(page)")
            try FileManager.default.copyItem(at: backupURL, to: damaged)
            try DamagedPage.ruin(damaged, page: page)
            if (try? BackupFile.check(damaged, key: key)) == nil {
                noticed += 1
            } else {
                #expect(try AppDatabase(url: damaged, key: key).everything() == original, "page \(page)")
            }
        }
        #expect(noticed > pages / 2)
    }

    @Test func checkSaysWhatIsWrong() throws {
        let database = try openWithSamples()
        try database.writeBackup(to: backupURL, key: key)
        func reason(_ url: URL, _ key: DatabaseKey) -> BackupError? {
            do {
                _ = try BackupFile.check(url, key: key)
                return nil
            } catch {
                return error as? BackupError
            }
        }
        #expect(reason(backupURL, .random()) == .wrongKey)

        // An empty file opens as an empty database, with any key.
        let empty = directory.url.appending(path: "empty")
        try Data().write(to: empty)
        #expect(reason(empty, key) == .notABackup)

        // Nothing can tell this from a backup with another key.
        let junk = directory.url.appending(path: "junk")
        try Data(repeating: 65, count: 20_000).write(to: junk)
        #expect(reason(junk, key) == .wrongKey)

        let damaged = directory.url.appending(path: "damaged")
        try FileManager.default.copyItem(at: backupURL, to: damaged)
        try DamagedPage.last.ruin(damaged)
        #expect(reason(damaged, key) == .damaged)

        try database.pool.write { try $0.execute(sql: "INSERT INTO grdb_migrations VALUES ('v99_future')") }
        let newer = directory.url.appending(path: "newer")
        try database.writeBackup(to: newer, key: key)
        #expect(reason(newer, key) == .newerVersion)
    }
}
