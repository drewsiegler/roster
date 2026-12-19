import Foundation
import GRDB

/// Restoring has two halves, so Drew can see what's in a backup before it replaces anything. `prepareRestore` copies it
/// into Roster's folder and checks it there. `finishRestore` puts it in place. Both work without a database that opens.
extension VaultSession {
    struct PendingRestore {
        let url: URL
        let key: DatabaseKey
        /// Drew typed this key, so the Keychain doesn't have it.
        let wasTyped: Bool
    }

    /// Copies a backup into Roster's folder, checks it, and brings its tables up to date there.
    ///
    /// The key is the typed recovery key, or else the open vault's, or else the one Touch ID unlocks. Throws
    /// `BackupError.wrongKey` if that isn't the backup's key, and `VaultError.restoreCanceled` if Roster locks meanwhile.
    public func prepareRestore(from url: URL, recoveryKey: String? = nil, reason: String) async throws -> BackupSummary {
        cancelRestore()
        let attempt = restoreAttempt
        let backupKey: DatabaseKey
        if let recoveryKey {
            backupKey = try RecoveryKey.databaseKey(from: recoveryKey)
        } else if let key {
            backupKey = try key.copy()
        } else {
            do {
                backupKey = try await keyStore.loadKey(reason: reason)
            } catch KeyStoreError.notFound {
                throw BackupError.wrongKey
            }
            guard attempt == restoreAttempt else {
                backupKey.wipe()
                throw VaultError.restoreCanceled
            }
        }

        restoreKey = backupKey
        let staged = stagingFolder.appending(path: "\(UUID().uuidString)/restore.sqlite")
        do {
            let summary = try await Self.stage(url, at: staged, key: backupKey)
            guard attempt == restoreAttempt else { throw VaultError.restoreCanceled }
            pendingRestore = PendingRestore(url: staged, key: backupKey, wasTyped: recoveryKey != nil)
            return summary
        } catch {
            backupKey.wipe()
            try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
            rmdir(stagingFolder.path(percentEncoded: false))
            throw attempt == restoreAttempt ? error : VaultError.restoreCanceled
        }
    }

    /// Replaces the database with the prepared backup and opens it.
    ///
    /// What was there is copied to the Backups folder first. If it's too damaged for that, or was never opened, its files
    /// are moved to the Set Aside folder. If anything else goes wrong, nothing changes.
    public func finishRestore() throws {
        guard let pending = pendingRestore else { throw VaultError.nothingToRestore }
        defer { cancelRestore() }

        var hasSafetyCopy = false
        if case .unlocked(let database) = state, let key {
            if isAsRestored, !hasChanged(database) {
                // Only the newest few copies are kept. Copying each backup Drew tries would push out the one that matters.
                hasSafetyCopy = true
            } else {
                do {
                    try makeBackupFolder()
                    try database.writeBackup(to: backups.beforeRestoreURL(at: now()), key: key)
                    hasSafetyCopy = true
                } catch where Self.isDamage(error) {
                    Self.logger.error("The database is too damaged to copy before a restore.")
                }
            }
            close(database)
        }

        let files = FileManager.default
        let path = databaseURL.path(percentEncoded: false)
        let hasChangesInTheWAL = Self.hasContents(path + "-wal")
        if !hasChangesInTheWAL {
            for suffix in ["-wal", "-shm"] where files.fileExists(atPath: path + suffix) { try files.removeItem(atPath: path + suffix) }
        }
        let keepsOldFiles = Self.databaseExists(at: databaseURL) && (!hasSafetyCopy || hasChangesInTheWAL)
        let moves = Self.movesToReplace(databaseURL, with: pending.url, settingAsideIn: keepsOldFiles ? try makeSetAsideFolder() : nil)
        // Before the swap. If Roster stopped between the two, backups with the old key would make the new one look wrong.
        if !backups.list().isEmpty, !opensABackup(pending.key) { try setOldBackupsAside() }
        for move in moves { try move.perform() }

        // A copy, because `cancelRestore` wipes the pending one.
        let key = try pending.key.copy()
        try open(with: key)
        isAsRestored = true
        // Today's backup has what was there before, and any trouble with it was about that too.
        owesBackup()
        if pending.wasTyped || (try? keyStore.hasKey()) == false { saveToKeychain(key) }
        Self.logger.notice("Restored a backup.")
    }

    /// True if the prepared backup has another key than what's in Roster now. Finishing then moves the backups to the Set
    /// Aside folder, where only the old recovery key opens them.
    public var restoreChangesKey: Bool {
        guard let restored = pendingRestore?.key else { return false }
        if let key { return !key.matches(restored) }
        return !backups.list().isEmpty && !opensABackup(restored)
    }

    /// Forgets the prepared backup. Safe to call at any time.
    public func cancelRestore() {
        restoreAttempt += 1
        restoreKey?.wipe()
        restoreKey = nil
        pendingRestore = nil
        try? FileManager.default.removeItem(at: stagingFolder)
    }

    /// True if `key` opens one of Roster's own backups, so it's the right key even though it doesn't open the database.
    func opensABackup(_ key: DatabaseKey) -> Bool {
        backups.list().contains { BackupFile.opens($0.url, with: key) }
    }

    public static func isDamage(_ error: any Error) -> Bool {
        if let error = error as? BackupError { return error == .damaged }
        return [.SQLITE_CORRUPT, .SQLITE_NOTADB].contains((error as? DatabaseError)?.resultCode)
    }

    // MARK: Files

    struct Move {
        let from: URL, to: URL

        /// Replaces whatever is at `to` in one step.
        func perform() throws {
            guard rename(from.path(percentEncoded: false), to.path(percentEncoded: false)) == 0 else {
                throw POSIXError(.init(rawValue: errno) ?? .EIO)
            }
        }
    }

    /// The steps that put `staged` in the database's place, in an order that's safe to stop after any of them.
    ///
    /// The WAL goes first. If it were still there when the new file arrived, SQLite would write the old changes over it.
    static func movesToReplace(_ database: URL, with staged: URL, settingAsideIn aside: URL?) -> [Move] {
        let name = database.lastPathComponent
        let folder = database.deletingLastPathComponent()
        let old = aside.map { aside in
            ["-wal", "-shm", ""].map { name + $0 }
                .filter { FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false)) }
                .map { Move(from: folder.appending(path: $0), to: aside.appending(path: $0)) }
        }
        return (old ?? []) + [Move(from: staged, to: database)]
    }

    /// Off the main actor, so Roster can still lock while a big file copies, or one in iCloud downloads.
    @concurrent private static func stage(_ url: URL, at staged: URL, key: DatabaseKey) async throws -> BackupSummary {
        try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Only what's in it. A backup that's locked in Finder or read-only would make a copy that can't be opened.
        let path = staged.path(percentEncoded: false)
        guard copyfile(url.path(percentEncoded: false), path, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        let summary = try BackupFile.check(staged, key: key)
        // Opening it runs any migrations it's missing. Better here than after it's in place.
        try AppDatabase(url: staged, key: key).close()
        guard !hasContents(path + "-wal") else { throw BackupError.damaged }
        return summary
    }
}
