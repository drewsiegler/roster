import Foundation
import RosterKit
@testable import Roster

/// The whole app with its own vault in a temporary directory, unlocked.
@MainActor
final class TestApp {
    let folder = FileManager.default.temporaryDirectory.appending(path: "RosterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let keyStore = RememberingKeyStore()
    let defaults = UserDefaults(suiteName: "RosterTests-\(UUID().uuidString)")!
    private(set) var model: AppModel
    private(set) var recoveryKey = ""
    var backupFolder: URL { folder.appending(path: "Vault/Backups") }
    var databaseURL: URL { folder.appending(path: "Vault/roster.sqlite") }

    init(isSetUp: Bool = true) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        model = Self.makeModel(folder: folder, keyStore: keyStore, defaults: defaults)
        guard isSetUp else { return }
        try model.vault.beginOnboarding()
        recoveryKey = model.vault.pendingRecoveryKey!.formatted
        try model.finishOnboarding(confirmation: String(recoveryKey.suffix(9)))
    }

    /// Closes the database too, as ``TestVault`` does.
    isolated deinit {
        if case .unlocked(let database) = model.vault.state { try? database.close() }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Quits and opens Roster again. It comes back locked.
    func relaunch() {
        model.lock(.quitting)
        model = Self.makeModel(folder: folder, keyStore: keyStore, defaults: defaults)
    }

    func add(_ name: String) throws { _ = try model.records!.records.create(.person, name: name) }

    func names() throws -> [String] { try model.records!.records.rows(RecordQuery()).map(\.name).sorted() }

    /// Writes a backup outside Roster's folder and has the next open panel choose it.
    @discardableResult
    func export(_ name: String = "export.rosterbackup") async throws -> URL {
        let url = folder.appending(path: name)
        try await model.exportBackup(to: url)
        model.panels.chooseFile = { _ in url }
        return url
    }

    /// Ruins a page that Roster doesn't need for unlocking, so only a backup notices.
    func ruinTheRecords() async throws {
        let original = try Data(contentsOf: databaseURL)
        for page in 1..<(original.count / 4096) {
            var ruined = original
            ruined.replaceSubrange((page * 4096 + 50)..<(page * 4096 + 114), with: Data(repeating: 7, count: 64))
            try ruined.write(to: databaseURL)
            let session = VaultSession(databaseURL: databaseURL, keyStore: keyStore)
            if (try? await session.unlock(reason: "test")) != nil, case .unlocked = session.state {
                defer { session.lock() }
                do { try await session.exportBackup(to: folder.appending(path: "probe")) } catch BackupError.damaged { return }
            }
        }
        throw BackupError.notABackup
    }

    private static func makeModel(folder: URL, keyStore: RememberingKeyStore, defaults: UserDefaults) -> AppModel {
        let settings = AppSettings(defaults: defaults)
        return AppModel(settings: settings, vault: VaultSession(
            databaseURL: folder.appending(path: "Vault/roster.sqlite"), keyStore: keyStore,
            backupsToKeep: settings.backupsToKeep, lastBackupFailure: settings.lastBackupFailure))
    }
}

/// Keeps the key like the Keychain does, without touching it or asking for Touch ID.
final class RememberingKeyStore: KeyStore, @unchecked Sendable {
    private var recoveryKey: String?
    /// What asking for the key throws, if anything.
    var error: KeyStoreError?
    /// Why Touch ID was asked for, each time.
    private(set) var reasons: [String] = []

    func hasKey() throws -> Bool { recoveryKey != nil }
    func loadKey(reason: String) async throws -> DatabaseKey {
        reasons.append(reason)
        if let error { throw error }
        guard let recoveryKey else { throw KeyStoreError.notFound }
        return try RecoveryKey.databaseKey(from: recoveryKey)
    }
    func saveKey(_ key: DatabaseKey) throws { recoveryKey = try RecoveryKey(for: key).formatted }
    func deleteKey() throws { recoveryKey = nil }
}
