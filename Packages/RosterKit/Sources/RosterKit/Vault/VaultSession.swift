import Foundation
import GRDB
import Observation
import os

public enum VaultError: Error, Equatable {
    case notConfirmed
    case wrongRecoveryKey
    case notUnlocked
    case databaseAlreadyExists
    /// The key is right, but the file can't be read. A backup can replace it.
    case databaseDamaged
    /// Roster locked, or Drew chose another file.
    case restoreCanceled
    case nothingToRestore
}

/// Why a backup didn't work.
public enum BackupFailure: String, Sendable {
    /// The database itself is damaged, so no backup will work until an older one is restored.
    case damaged
    /// Most likely the disk is full.
    case other
}

/// Owns the key and the open database. Locking drops both, and nothing else may keep a reference to either.
@MainActor
@Observable
public final class VaultSession {
    public enum State {
        /// There's no database yet.
        case onboarding
        case locked
        /// There's a database, but no key in the Keychain that opens it.
        case recovery
        case unlocked(AppDatabase)
    }

    public internal(set) var state: State
    /// The new recovery key to show during onboarding, until it's confirmed.
    public private(set) var pendingRecoveryKey: RecoveryKey?
    /// True if the app locked while a recovery key was on screen. That key was never used.
    public private(set) var onboardingWasInterrupted = false
    /// True if the app is open but the Keychain wouldn't take the key, so the next unlock needs the recovery key.
    public private(set) var keychainSaveFailed = false

    /// Why the last try at a backup didn't work, or nil if it did. The app remembers this between launches.
    public private(set) var lastBackupFailure: BackupFailure?
    /// How many days' backups to keep.
    @ObservationIgnored public var backupsToKeep: Int

    @ObservationIgnored private(set) var key: DatabaseKey?
    @ObservationIgnored private var pendingKey: DatabaseKey?
    /// Goes up on every lock, so a Touch ID answer that arrives after a lock is ignored.
    @ObservationIgnored private var lockCount = 0
    @ObservationIgnored private var isUnlocking = false
    @ObservationIgnored var pendingRestore: PendingRestore?
    /// The backup's key while it's being checked, so locking can wipe it.
    @ObservationIgnored var restoreKey: DatabaseKey?
    /// Goes up whenever a restore starts or is canceled, so one that's still copying knows to stop.
    @ObservationIgnored var restoreAttempt = 0
    /// What the database's count of changes was when it was opened or last backed up. Nil if a backup is owed anyway.
    @ObservationIgnored private var backedUpChanges: Int?

    @ObservationIgnored private var changesWhenOpened = 0
    /// True if the database is a backup that was restored, with nothing changed since, even if Roster locked in between.
    @ObservationIgnored var isAsRestored = false

    let databaseURL: URL
    let keyStore: any KeyStore
    let now: () -> Date
    static let logger = Logger(subsystem: "io.github.drewsiegler.roster", category: "vault")

    public init(
        databaseURL: URL, keyStore: any KeyStore, backupsToKeep: Int = 14, lastBackupFailure: BackupFailure? = nil,
        now: @escaping () -> Date = { .now }
    ) {
        self.databaseURL = databaseURL
        self.keyStore = keyStore
        self.backupsToKeep = backupsToKeep
        self.lastBackupFailure = lastBackupFailure
        self.now = now
        if !Self.databaseExists(at: databaseURL) {
            state = .onboarding
        } else if (try? keyStore.hasKey()) == false {
            state = .recovery
        } else {
            state = .locked
        }
    }

    // MARK: Onboarding

    /// Makes a new key and its recovery key, in memory only.
    public func beginOnboarding() throws {
        // A new key over an existing database would lock Drew out of it for good.
        guard case .onboarding = state, !Self.databaseExists(at: databaseURL) else { throw VaultError.databaseAlreadyExists }
        let key = DatabaseKey.random()
        pendingRecoveryKey = try RecoveryKey(for: key)
        pendingKey?.wipe()
        pendingKey = key
    }

    /// Creates the database once Drew has typed the last two groups of the recovery key.
    public func finishOnboarding(confirmation: String) throws {
        guard let pendingKey, let pendingRecoveryKey, pendingRecoveryKey.isConfirmed(by: confirmation) else {
            throw VaultError.notConfirmed
        }
        guard !Self.databaseExists(at: databaseURL) else { throw VaultError.databaseAlreadyExists }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try setOldBackupsAside()
        // The database comes first. If the app stops before the Keychain has the key, the recovery key still opens it.
        try open(with: pendingKey)
        isAsRestored = false
        saveToKeychain(pendingKey)
        self.pendingKey = nil
        self.pendingRecoveryKey = nil
        onboardingWasInterrupted = false
    }

    // MARK: Unlocking and locking

    /// Prompts for Touch ID and opens the database. Moves to `.recovery` if the Keychain has no key that works.
    public func unlock(reason: String) async throws {
        guard case .locked = state, !isUnlocking, isDatabaseStillThere() else { return }
        isUnlocking = true
        defer { isUnlocking = false }

        let lockCountAtStart = lockCount
        let key: DatabaseKey
        do {
            key = try await keyStore.loadKey(reason: reason)
        } catch KeyStoreError.notFound {
            if case .locked = state { state = .recovery }
            return
        }
        guard lockCount == lockCountAtStart, case .locked = state else {
            key.wipe()
            return
        }
        do {
            try open(with: key)
        } catch where Self.isDamage(error) && isRightKey(key, after: error) {
            key.wipe()
            throw VaultError.databaseDamaged
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            key.wipe()
            state = .recovery
            Self.logger.notice("The key in the Keychain doesn’t open the database.")
        } catch {
            key.wipe()
            throw error
        }
    }

    /// Opens the database with a typed recovery key, then stores the key in the Keychain again.
    public func recover(with text: String) throws {
        switch state {
        case .locked, .recovery: break
        case .onboarding, .unlocked: return
        }
        let key = try RecoveryKey.databaseKey(from: text)
        guard isDatabaseStillThere() else { return }
        do {
            try open(with: key)
        } catch where Self.isDamage(error) && isRightKey(key, after: error) {
            key.wipe()
            throw VaultError.databaseDamaged
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            key.wipe()
            throw VaultError.wrongRecoveryKey
        } catch {
            key.wipe()
            throw error
        }
        saveToKeychain(key)
    }

    /// Backs up, closes the database and drops the key. Safe to call at any time.
    public func lock() {
        lockCount += 1
        cancelRestore()
        if pendingKey != nil {
            pendingKey?.wipe()
            pendingKey = nil
            pendingRecoveryKey = nil
            onboardingWasInterrupted = true
        }
        guard case .unlocked(let database) = state else { return }
        state = .locked
        if let key, needsBackup(database) { try? backUp(database, key: key) }
        close(database)
        Self.logger.info("Locked.")
    }

    /// Drops the key and lets go of the database.
    func close(_ database: AppDatabase) {
        state = .locked
        keychainSaveFailed = false
        if hasChanged(database) { isAsRestored = false }
        key?.wipe()
        key = nil
        do {
            try database.close()
        } catch {
            // The connection is still released along with `database`.
            Self.logger.error("The database didn’t close cleanly.")
        }
    }

    // MARK: Backups

    public var backups: BackupStore { BackupStore(folder: folder.appending(path: "Backups")) }

    /// Makes today's backup, or brings it up to date.
    public func backUpNow() throws {
        guard case .unlocked(let database) = state, let key else { throw VaultError.notUnlocked }
        try backUp(database, key: key)
    }

    /// Writes a backup to a place Drew chose. It's made and checked in Roster's folder first, because outside it the
    /// sandbox allows only the one file.
    public func exportBackup(to url: URL) async throws {
        guard case .unlocked(let database) = state, let key else { throw VaultError.notUnlocked }
        let staged = stagingFolder.appending(path: "\(UUID().uuidString)/export")
        defer {
            try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
            rmdir(stagingFolder.path(percentEncoded: false))
        }
        try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
        try database.writeBackup(to: staged, key: key)
        try await Self.copy(staged, to: url)
        Self.logger.notice("Exported a backup.")
    }

    /// Off the main actor, because the place Drew chose can be slow.
    @concurrent private static func copy(_ staged: URL, to url: URL) async throws {
        try Data(contentsOf: staged, options: .alwaysMapped).write(to: url, options: .atomic)
    }

    private func needsBackup(_ database: AppDatabase) -> Bool {
        guard lastBackupFailure == nil, let backedUpChanges else { return true }
        return database.changeCount != backedUpChanges
            || !FileManager.default.fileExists(atPath: backups.dailyURL(for: now()).path(percentEncoded: false))
    }

    private func backUp(_ database: AppDatabase, key: DatabaseKey) throws {
        let today = backups.dailyURL(for: now())
        do {
            try makeBackupFolder()
            try database.writeBackup(to: today, key: key)
        } catch {
            lastBackupFailure = Self.isDamage(error) ? .damaged : .other
            Self.logger.error("The backup failed (SQLite code \((error as? DatabaseError)?.extendedResultCode.rawValue ?? 0, privacy: .public)).")
            throw error
        }
        lastBackupFailure = nil
        backedUpChanges = database.changeCount
        // Only after a good backup, so a run of failures can't use up the older ones.
        backups.prune(keeping: backupsToKeep, new: today)
        Self.logger.notice("Backed up.")
    }

    /// Gets the Backups folder ready for another one.
    func makeBackupFolder() throws {
        try FileManager.default.createDirectory(at: backups.folder, withIntermediateDirectories: true)
        backups.removeUnfinished()
    }

    func hasChanged(_ database: AppDatabase) -> Bool { database.changeCount != changesWhenOpened }

    /// Makes the next lock back up, even if nothing changes before then.
    func owesBackup() {
        backedUpChanges = nil
        lastBackupFailure = nil
    }

    /// Old backups have another key. A new vault would replace them one day at a time.
    func setOldBackupsAside() throws {
        guard FileManager.default.fileExists(atPath: backups.folder.path(percentEncoded: false)) else { return }
        let aside = try makeSetAsideFolder()
        try FileManager.default.moveItem(at: backups.folder, to: aside.appending(path: "Backups"))
    }

    /// A new folder for files Roster can't use any more but won't delete.
    func makeSetAsideFolder() throws -> URL {
        let aside = folder.appending(path: "Set Aside/\(Int(now().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(4))")
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        return aside
    }

    // MARK: Recovery key

    /// Prompts for Touch ID, even though the app is already unlocked, and returns the recovery key to show.
    public func revealRecoveryKey(reason: String) async throws -> RecoveryKey {
        guard case .unlocked = state else { throw VaultError.notUnlocked }
        let lockCountAtStart = lockCount
        let key = try await keyStore.loadKey(reason: reason)
        defer { key.wipe() }
        guard lockCount == lockCountAtStart, case .unlocked = state else { throw VaultError.notUnlocked }
        return try RecoveryKey(for: key)
    }

    /// Prompts for Touch ID before an export, even though the app is already unlocked. Throws if it's canceled or
    /// fails, or if Roster locked meanwhile.
    public func confirmPresence(reason: String) async throws {
        guard case .unlocked = state else { throw VaultError.notUnlocked }
        let lockCountAtStart = lockCount
        let key = try await keyStore.loadKey(reason: reason)
        key.wipe()
        guard lockCount == lockCountAtStart, case .unlocked = state else { throw VaultError.notUnlocked }
    }

    // MARK: Starting over (Debug only)

    #if DEBUG
    /// Ruins the first page of the test database, to try out restoring. The backup made on locking is fine.
    public func damageDatabase() throws {
        lock()
        let file = try FileHandle(forUpdating: databaseURL)
        defer { try? file.close() }
        try file.seek(toOffset: 50)
        try file.write(contentsOf: Data(repeating: 7, count: 64))
    }

    /// Goes back to onboarding for another test run. The old vault is moved aside, never deleted.
    public func startOver() throws {
        lock()
        if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            let aside = "\(folder.lastPathComponent)-old-\(Int(Date.now.timeIntervalSince1970 * 1000))"
            // The folder goes first. If the app stops here, the old recovery key still opens the old vault.
            try FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appending(path: aside))
        }
        try keyStore.deleteKey()
        onboardingWasInterrupted = false
        state = .onboarding
    }
    #endif

    // MARK: Private

    private var folder: URL { databaseURL.deletingLastPathComponent() }
    /// Holds a backup while it's checked. It's empty the rest of the time.
    var stagingFolder: URL { folder.appending(path: "Staging") }

    /// Goes to onboarding if the file has vanished, because opening it would make a new, empty one without a word.
    private func isDatabaseStillThere() -> Bool {
        if Self.databaseExists(at: databaseURL) { return true }
        state = .onboarding
        return false
    }

    /// Encrypted bytes look the same whether the key is wrong or the first page is ruined. A backup it opens settles it.
    private func isRightKey(_ key: DatabaseKey, after error: any Error) -> Bool {
        (error as? DatabaseError)?.resultCode == .SQLITE_CORRUPT || opensABackup(key)
    }

    func open(with key: DatabaseKey) throws {
        // A WAL with something in it means Roster stopped without locking, so there was no backup either.
        let stoppedWithoutLocking = Self.hasContents(databaseURL.path(percentEncoded: false) + "-wal")
        let database = try AppDatabase(url: databaseURL, key: key)
        changesWhenOpened = database.changeCount
        backedUpChanges = stoppedWithoutLocking ? nil : changesWhenOpened
        self.key = key
        state = .unlocked(database)
    }

    func saveToKeychain(_ key: DatabaseKey) {
        do {
            try keyStore.saveKey(key)
            keychainSaveFailed = false
        } catch {
            keychainSaveFailed = true
            Self.logger.error("The Keychain didn’t accept the key.")
        }
    }

    /// Whether there's a database with anything in it. If that can't be checked, assume there is.
    static func databaseExists(at url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        return ["", "-wal"].contains { hasContents(path + $0) }
    }

    nonisolated static func hasContents(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int != 0
    }
}
