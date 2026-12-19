import Foundation
import GRDB
import Testing
@testable import RosterKit

/// Roster backs itself up while it locks.
@MainActor
final class VaultBackupTests {
    private let directory: TemporaryDirectory
    private let keyStore = InMemoryKeyStore()
    private var now = Timestamp.date(fromDay: "2026-12-19")!
    private lazy var vaultFolder = directory.url.appending(path: "Vault")
    private var backupFolder: URL { vaultFolder.appending(path: "Backups") }
    private var todaysBackup: URL { backupFolder.appending(path: "roster-2026-12-19.rosterbackup") }

    init() throws {
        directory = try TemporaryDirectory()
    }

    private func makeSession(in folder: URL? = nil) -> VaultSession {
        VaultSession(databaseURL: (folder ?? vaultFolder).appending(path: "roster.sqlite"), keyStore: keyStore, now: { [unowned self] in now })
    }

    private func onboarded() throws -> VaultSession {
        let session = makeSession()
        try session.beginOnboarding()
        try session.finishOnboarding(confirmation: #require(session.pendingRecoveryKey).groups.suffix(2).joined())
        return session
    }

    private func add(_ name: String, to session: VaultSession) throws {
        _ = try RecordRepository(#require(session.database)).create(.person, name: name)
    }

    private func names(in backup: URL) throws -> [String] {
        let key = try DatabaseKey(bytes: #require(keyStore.bytes))
        _ = try BackupFile.check(backup, key: key)
        return try DatabaseQueue(path: backup.path(percentEncoded: false), configuration: .encrypted(with: key))
            .read { try String.fetchAll($0, sql: "SELECT name FROM record ORDER BY name") }
    }

    private func identity(of url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.systemFileNumber] as? Int)
    }

    private func setWritable(_ isWritable: Bool) throws {
        try FileManager.default.setAttributes([.posixPermissions: isWritable ? 0o700 : 0o500], ofItemAtPath: backupFolder.path(percentEncoded: false))
    }

    @Test func lockingMakesTodaysBackup() throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        #expect(session.backups.list().isEmpty)
        session.lock()
        #expect(session.backups.list().map(\.url.lastPathComponent) == ["roster-2026-12-19.rosterbackup"])
        #expect(try names(in: todaysBackup) == ["Sample One"])
        #expect(session.lastBackupFailure == nil)
    }

    @Test func lockingAgainAfterAChangeRefreshesIt() async throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        session.lock()
        try await session.unlock(reason: "test")
        try add("Sample Two", to: session)
        session.lock()
        #expect(session.backups.list().count == 1)
        #expect(try names(in: todaysBackup) == ["Sample One", "Sample Two"])
    }

    @Test func lockingWithNoChangesWritesNothing() async throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        session.lock()
        let before = try identity(of: todaysBackup)
        try await session.unlock(reason: "test")
        _ = try RecordRepository(#require(session.database)).rows(RecordQuery())
        session.lock()
        #expect(try identity(of: todaysBackup) == before)
    }

    @Test func eachDayGetsItsOwn() async throws {
        let session = try onboarded()
        session.lock()
        now += 86_400
        try await session.unlock(reason: "test")
        session.lock()
        #expect(session.backups.list().map(\.url.lastPathComponent) == ["roster-2026-12-20.rosterbackup", "roster-2026-12-19.rosterbackup"])
    }

    /// Roster never got to lock, so the backup is missing the last changes. The next lock catches up, with no new change.
    @Test func changesFromACrashAreBackedUpNextTime() async throws {
        let session = try onboarded()
        session.lock()
        try await session.unlock(reason: "test")
        try add("Sample One", to: session)
        // What's on disk now is what a crash would leave behind.
        let crashed = directory.url.appending(path: "Crashed")
        try FileManager.default.copyItem(at: vaultFolder, to: crashed)
        #expect(try names(in: crashed.appending(path: "Backups/roster-2026-12-19.rosterbackup")) == [])

        let next = makeSession(in: crashed)
        try await next.unlock(reason: "test")
        next.lock()
        #expect(try names(in: crashed.appending(path: "Backups/roster-2026-12-19.rosterbackup")) == ["Sample One"])
    }

    @Test func aFailedBackupStillLocks() async throws {
        let session = try onboarded()
        session.lock()
        let good = try Data(contentsOf: todaysBackup)
        try await session.unlock(reason: "test")
        try add("Sample One", to: session)
        try setWritable(false)
        defer { try? setWritable(true) }
        weak let database = session.database
        session.lock()

        guard case .locked = session.state else { Issue.record("Not locked"); return }
        #expect(session.key == nil)
        #expect(database == nil)
        #expect(session.lastBackupFailure == .other)
        #expect(try Data(contentsOf: todaysBackup) == good)

        // Nothing changes the next time, but the failed backup is still owed.
        try setWritable(true)
        try await session.unlock(reason: "test")
        #expect(session.lastBackupFailure == .other)
        session.lock()
        #expect(session.lastBackupFailure == nil)
        #expect(try names(in: todaysBackup) == ["Sample One"])
    }

    /// A run of failures mustn't use up the good backups.
    @Test func pruningWaitsForAGoodBackup() async throws {
        let session = try onboarded()
        session.lock()
        for day in 10...15 { try Data().write(to: backupFolder.appending(path: "roster-2026-11-\(day).rosterbackup")) }
        session.backupsToKeep = 2
        now += 86_400
        // A folder with something in it can't be replaced by a file, so this backup fails.
        try FileManager.default.createDirectory(
            at: backupFolder.appending(path: "roster-2026-12-20.rosterbackup/in the way"), withIntermediateDirectories: true)
        try await session.unlock(reason: "test")
        try add("Sample One", to: session)
        session.lock()
        #expect(session.lastBackupFailure == .other)
        #expect(session.backups.list().count == 8)
    }

    @Test func oldBackupsGoOnceThereAreEnough() async throws {
        let session = try onboarded()
        session.backupsToKeep = 2
        session.lock()
        for day in 10...15 { try Data().write(to: backupFolder.appending(path: "roster-2026-11-\(day).rosterbackup")) }
        now += 86_400
        try await session.unlock(reason: "test")
        session.lock()
        #expect(session.backups.list().map(\.url.lastPathComponent) == ["roster-2026-12-20.rosterbackup", "roster-2026-12-19.rosterbackup"])
    }

    @Test func backingUpByHandWorksWhileUnlocked() throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        try session.backUpNow()
        #expect(try names(in: todaysBackup) == ["Sample One"])
        session.lock()
        #expect(throws: VaultError.notUnlocked) { try session.backUpNow() }
    }

    @Test func exportingWritesABackupAnywhere() async throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        let chosen = directory.url.appending(path: "Roster 2026-12-19.rosterbackup")
        // Drew agreed to replace this one in the save panel.
        try Data("an older export".utf8).write(to: chosen)
        try await session.exportBackup(to: chosen)
        #expect(try names(in: chosen) == ["Sample One"])
        #expect(try directory.files().keys.sorted() == [chosen.lastPathComponent])
        #expect(!FileManager.default.fileExists(atPath: vaultFolder.appending(path: "Staging").path(percentEncoded: false)))
        #expect(session.backups.list().isEmpty)
    }

    @Test func aFailedExportLeavesNothingBehind() async throws {
        let session = try onboarded()
        await #expect(throws: (any Error).self) {
            try await session.exportBackup(to: directory.url.appending(path: "No Such Folder/export.rosterbackup"))
        }
        #expect(!FileManager.default.fileExists(atPath: vaultFolder.appending(path: "Staging").path(percentEncoded: false)))
        #expect(session.lastBackupFailure == nil)
        session.lock()
        await #expect(throws: VaultError.notUnlocked) { try await session.exportBackup(to: directory.url.appending(path: "x")) }
    }

    /// Damage further in doesn't stop Roster from opening. Free space wouldn't help, so it can't be blamed for it.
    @Test func damageIsTheReasonGiven() async throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        let root = try await #require(session.database).pool.read { try Int.fetchOne($0, sql: "SELECT rootpage FROM sqlite_master WHERE name = 'record'") }
        session.lock()
        let good = try Data(contentsOf: todaysBackup)
        try DamagedPage.ruin(vaultFolder.appending(path: "roster.sqlite"), page: #require(root) - 1)
        try await session.unlock(reason: "test")
        #expect(throws: (any Error).self) { try session.backUpNow() }
        #expect(session.lastBackupFailure == .damaged)
        session.lock()
        #expect(try Data(contentsOf: todaysBackup) == good)
    }

    /// They hold everything that was in Roster then, including anyone deleted forever since.
    @Test func unfinishedBackupsFromOtherDaysGo() throws {
        let session = try onboarded()
        try session.backUpNow()
        let names = [".roster-2026-12-01.rosterbackup.unfinished", ".before-restore-2026-12-01-101500.rosterbackup.unfinished-journal"]
        for name in names { try Data("x".utf8).write(to: backupFolder.appending(path: name)) }
        try Data("x".utf8).write(to: backupFolder.appending(path: ".DS_Store"))
        try session.backUpNow()
        #expect(try FileManager.default.contentsOfDirectory(atPath: backupFolder.path(percentEncoded: false)).sorted()
            == [".DS_Store", todaysBackup.lastPathComponent])
    }

    /// If the clock was wrong for a while, there can be enough later backups to make today's look like the oldest.
    @Test func aNewBackupIsNeverTheOneThatGoes() throws {
        let session = try onboarded()
        session.backupsToKeep = 3
        for day in 1...3 {
            now = Timestamp.date(fromDay: "2027-02-0\(day)")!
            try session.backUpNow()
        }
        now = Timestamp.date(fromDay: "2026-12-19")!
        try session.backUpNow()
        #expect(session.backups.list().map(\.url.lastPathComponent)
            == ["roster-2027-02-03.rosterbackup", "roster-2027-02-02.rosterbackup", "roster-2026-12-19.rosterbackup"])
    }

    /// They have another key, and the new vault would replace them one day at a time.
    @Test func aNewVaultSetsOldBackupsAside() throws {
        let session = try onboarded()
        try add("Sample One", to: session)
        session.lock()
        let old = try Data(contentsOf: todaysBackup)
        // The database goes missing, so Roster thinks it's new.
        try FileManager.default.moveItem(at: vaultFolder.appending(path: "roster.sqlite"), to: directory.url.appending(path: "lost"))
        let fresh = try onboarded()
        #expect(fresh.backups.list().isEmpty)
        fresh.lock()
        #expect(fresh.backups.list().count == 1)
        let aside = try FileManager.default.subpathsOfDirectory(atPath: vaultFolder.appending(path: "Set Aside").path(percentEncoded: false))
        let moved = try #require(aside.first { $0.hasSuffix("Backups/roster-2026-12-19.rosterbackup") })
        #expect(try Data(contentsOf: vaultFolder.appending(path: "Set Aside/\(moved)")) == old)
    }
}
