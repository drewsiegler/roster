import Foundation
import GRDB
import Observation
import os

public enum VaultError: Error, Equatable {
    case notConfirmed
    case wrongRecoveryKey
    case notUnlocked
    case databaseAlreadyExists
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

    public private(set) var state: State
    /// The new recovery key to show during onboarding, until it's confirmed.
    public private(set) var pendingRecoveryKey: RecoveryKey?
    /// True if the app locked while a recovery key was on screen. That key was never used.
    public private(set) var onboardingWasInterrupted = false
    /// True if the app is open but the Keychain wouldn't take the key, so the next unlock needs the recovery key.
    public private(set) var keychainSaveFailed = false

    @ObservationIgnored private(set) var key: DatabaseKey?
    @ObservationIgnored private var pendingKey: DatabaseKey?
    /// Goes up on every lock, so a Touch ID answer that arrives after a lock is ignored.
    @ObservationIgnored private var lockCount = 0
    @ObservationIgnored private var isUnlocking = false

    private let databaseURL: URL
    private let keyStore: any KeyStore
    private static let logger = Logger(subsystem: "io.github.drewsiegler.roster", category: "vault")

    public init(databaseURL: URL, keyStore: any KeyStore) {
        self.databaseURL = databaseURL
        self.keyStore = keyStore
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
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The database comes first. If the app stops before the Keychain has the key, the recovery key still opens it.
        try open(with: pendingKey)
        saveToKeychain(pendingKey)
        self.pendingKey = nil
        self.pendingRecoveryKey = nil
        onboardingWasInterrupted = false
    }

    // MARK: Unlocking and locking

    /// Prompts for Touch ID and opens the database. Moves to `.recovery` if the Keychain has no key that works.
    public func unlock(reason: String) async throws {
        guard case .locked = state, !isUnlocking else { return }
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
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            key.wipe()
            state = .recovery
            Self.logger.notice("The key in the Keychain doesn't open the database.")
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
        do {
            try open(with: key)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            key.wipe()
            throw VaultError.wrongRecoveryKey
        } catch {
            key.wipe()
            throw error
        }
        saveToKeychain(key)
    }

    /// Closes the database and drops the key. Safe to call at any time.
    public func lock() {
        lockCount += 1
        if pendingKey != nil {
            pendingKey?.wipe()
            pendingKey = nil
            pendingRecoveryKey = nil
            onboardingWasInterrupted = true
        }
        guard case .unlocked(let database) = state else { return }
        state = .locked
        keychainSaveFailed = false
        key?.wipe()
        key = nil
        do {
            try database.close()
        } catch {
            // The connection is still released along with `database`.
            Self.logger.error("The database didn't close cleanly on lock.")
        }
        Self.logger.info("Locked.")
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

    // MARK: Starting over (Debug only)

    #if DEBUG
    /// Goes back to onboarding for another test run. The old vault is moved aside, never deleted.
    public func startOver() throws {
        lock()
        let folder = databaseURL.deletingLastPathComponent()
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

    private func open(with key: DatabaseKey) throws {
        let database = try AppDatabase(url: databaseURL, key: key)
        self.key = key
        state = .unlocked(database)
    }

    private func saveToKeychain(_ key: DatabaseKey) {
        do {
            try keyStore.saveKey(key)
            keychainSaveFailed = false
        } catch {
            keychainSaveFailed = true
            Self.logger.error("The Keychain didn't accept the key.")
        }
    }

    /// Whether there's a database with anything in it. If that can't be checked, assume there is.
    private static func databaseExists(at url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        return ["", "-wal"].contains { suffix in
            guard FileManager.default.fileExists(atPath: path + suffix) else { return false }
            let attributes = try? FileManager.default.attributesOfItem(atPath: path + suffix)
            return (attributes?[.size] as? Int) != 0
        }
    }
}
