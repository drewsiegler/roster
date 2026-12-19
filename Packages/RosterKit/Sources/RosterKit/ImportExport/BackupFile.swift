import Foundation
import GRDB

public enum BackupError: Error, Equatable {
    /// Another key, or not a Roster file at all. Encrypted bytes look the same either way.
    case wrongKey
    case notABackup
    case damaged
    /// A newer version of Roster made it.
    case newerVersion
}

/// What's in a backup, for Drew to check before restoring it.
public struct BackupSummary: Equatable, Sendable {
    public let recordCount: Int
}

/// A `.rosterbackup` file: a whole Roster database in one encrypted file.
public enum BackupFile {
    /// Reads every page. Throws a `BackupError` if the file can't be restored.
    public static func check(_ url: URL, key: DatabaseKey) throws -> BackupSummary {
        let (summary, isNewer) = try read(url, key: key)
        if isNewer { throw BackupError.newerVersion }
        return summary
    }

    /// True if `key` is the file's key, even if something further in is damaged.
    static func opens(_ url: URL, with key: DatabaseKey) -> Bool {
        var configuration = Configuration.encrypted(with: key)
        configuration.readonly = true
        guard let queue = try? DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration) else { return false }
        defer { try? queue.close() }
        return (try? queue.read { try $0.tableExists("record") }) == true
    }

    static func read(_ url: URL, key: DatabaseKey) throws -> (BackupSummary, isNewer: Bool) {
        var configuration = Configuration.encrypted(with: key)
        configuration.readonly = true
        do {
            let queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
            defer { try? queue.close() }
            return try queue.read { db in
                // `cipher_integrity_check` isn't enough: it passes a copy in which a damaged page was replaced by blanks.
                guard try String.fetchAll(db, sql: "PRAGMA quick_check") == ["ok"] else { throw BackupError.damaged }
                // An empty file opens as an empty database, with any key.
                guard try db.tableExists("record"), try db.tableExists("grdb_migrations") else { throw BackupError.notABackup }
                let summary = BackupSummary(recordCount: try Int.fetchOne(db, sql: "SELECT count(*) FROM record") ?? 0)
                return (summary, try DatabaseMigrator.roster.hasBeenSuperseded(db))
            }
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            throw BackupError.wrongKey
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CORRUPT {
            throw BackupError.damaged
        }
    }
}

extension AppDatabase {
    /// Writes everything in the database to one encrypted file at `url`.
    ///
    /// Whatever is at `url` now is replaced only once the new file has been checked.
    public func writeBackup(to url: URL, key: DatabaseKey) throws {
        let unfinished = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).unfinished")
        let files = FileManager.default
        func removeUnfinished() {
            for suffix in ["", "-journal", "-wal", "-shm"] {
                try? files.removeItem(atPath: unfinished.path(percentEncoded: false) + suffix)
            }
        }
        removeUnfinished()
        do {
            let copy = try DatabaseQueue(path: unfinished.path(percentEncoded: false), configuration: .encrypted(with: key))
            do {
                try pool.backup(to: copy)
                // The copy comes out in WAL mode, which would need other files beside it.
                try copy.writeWithoutTransaction { _ = try String.fetchOne($0, sql: "PRAGMA journal_mode = DELETE") }
            } catch {
                try? copy.close()
                throw error
            }
            try copy.close()
            _ = try BackupFile.read(unfinished, key: key)
            guard rename(unfinished.path(percentEncoded: false), url.path(percentEncoded: false)) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.init(rawValue: errno) ?? .EIO)])
            }
        } catch {
            removeUnfinished()
            throw error
        }
    }
}
