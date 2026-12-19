import Foundation
import GRDB
import Testing
@testable import RosterKit

@MainActor
final class VaultRestoreTests {
    private let directory: TemporaryDirectory
    private let keyStore = InMemoryKeyStore()
    private var now = Timestamp.date(fromDay: "2026-12-19")!
    private var vaultFolder: URL { directory.url.appending(path: "Vault") }
    private var databaseURL: URL { vaultFolder.appending(path: "roster.sqlite") }
    /// Somewhere outside Roster's folder, like the Desktop.
    private var exported: URL { directory.url.appending(path: "Roster 2026-12-19.rosterbackup") }

    init() throws {
        directory = try TemporaryDirectory()
    }

    private func makeSession(in folder: URL? = nil, keyStore: InMemoryKeyStore? = nil) -> VaultSession {
        VaultSession(
            databaseURL: (folder ?? vaultFolder).appending(path: "roster.sqlite"), keyStore: keyStore ?? self.keyStore,
            now: { [unowned self] in now })
    }

    private func onboard(_ session: VaultSession) throws -> String {
        try session.beginOnboarding()
        let recoveryKey = try #require(session.pendingRecoveryKey)
        try session.finishOnboarding(confirmation: recoveryKey.groups.suffix(2).joined())
        return recoveryKey.formatted
    }

    private func add(_ name: String, to session: VaultSession) throws {
        _ = try RecordRepository(#require(session.database)).create(.person, name: name)
    }

    private func deleteEverything(in database: AppDatabase) throws {
        try database.pool.write { try $0.execute(sql: "DELETE FROM record; DELETE FROM tag") }
    }

    private func names(_ session: VaultSession) throws -> [String] {
        try #require(session.database).pool.read { try String.fetchAll($0, sql: "SELECT name FROM record ORDER BY name") }
    }

    private func isHealthy(_ session: VaultSession) throws -> Bool {
        try #require(session.database).pool.read { try String.fetchAll($0, sql: "PRAGMA quick_check") } == ["ok"]
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: vaultFolder.appending(path: path).path(percentEncoded: false))
    }

    private func setAsideFiles() -> [String] {
        ((try? FileManager.default.subpathsOfDirectory(atPath: vaultFolder.appending(path: "Set Aside").path(percentEncoded: false))) ?? [])
            .filter { $0.contains(".") }.map { String($0.drop { $0 != "/" }.dropFirst()) }.sorted()
    }

    /// A vault with "Sample One" in `exported`, and "Sample Two" added after that. It's locked.
    private func vaultWithABackup() throws -> (session: VaultSession, recoveryKey: String) {
        let session = makeSession()
        let recoveryKey = try onboard(session)
        try add("Sample One", to: session)
        try #require(session.database).writeBackup(to: exported, key: #require(session.key))
        try add("Sample Two", to: session)
        session.lock()
        return (session, recoveryKey)
    }

    // MARK: A healthy vault

    @Test func restoringBringsEverythingBack() async throws {
        let session = makeSession()
        _ = try onboard(session)
        let database = try #require(session.database)
        try SampleData.generate(count: 200, into: database)
        _ = try TagRepository(database).add(["Housing"], to: [RecordRepository(database).rows(RecordQuery())[0].id])
        try database.writeBackup(to: exported, key: #require(session.key))
        let original = try database.everything()
        try deleteEverything(in: database)
        try add("Added Since", to: session)

        let summary = try await session.prepareRestore(from: exported, reason: "test")
        #expect(summary == BackupSummary(recordCount: 200))
        #expect(try names(session) == ["Added Since"])
        try session.finishRestore()
        let restored = try #require(session.database).everything()
        #expect(restored == original)
        #expect(try isHealthy(session))
        #expect(!exists("Staging"))

        let records = RecordRepository(try #require(session.database))
        let name = try records.rows(RecordQuery())[0].name
        let found = try records.rows(RecordQuery(searchText: name))
        #expect(!found.isEmpty)
    }

    /// One from before log entries had drafts.
    @Test func aBackupFromAnOlderRosterIsBroughtUpToDate() async throws {
        let session = makeSession()
        _ = try onboard(session)
        let old = try DatabasePool(path: exported.path(percentEncoded: false), configuration: .encrypted(with: #require(session.key)))
        try DatabaseMigrator.roster.migrate(old, upTo: "v1_initial")
        try await old.write { try $0.execute(sql: "INSERT INTO record (id, kind, name, createdAt, updatedAt) VALUES ('1', 'person', 'Sample One', '', '')") }
        try await old.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        try old.close()
        _ = try await session.prepareRestore(from: exported, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One"])
        #expect(try DraftRepository(#require(session.database)).load() == nil)
    }

    @Test func theSafetyCopyHasWhatWasReplaced() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One"])
        let copy = try #require(session.backups.list().first { $0.isBeforeRestore })
        _ = try await session.prepareRestore(from: copy.url, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One", "Sample Two"])
        #expect(setAsideFiles() == [])
        #expect(keyStore.prompts.count == 1)
    }

    /// Today's backup should match Roster again after the next lock.
    @Test func theNextLockBacksUpWhatWasRestored() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        try session.finishRestore()
        session.lock()
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: session.backups.dailyURL(for: now), reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One"])
    }

    /// SQLite would replay an old WAL over the restored records.
    @Test func anOldWALIsNeverReplayed() async throws {
        let (session, _) = try vaultWithABackup()
        // Roster stopped without locking, so there are changes in the WAL, and the database isn't open.
        try await session.unlock(reason: "test")
        try add("Sample Three", to: session)
        let crashed = directory.url.appending(path: "Crashed")
        try FileManager.default.copyItem(at: vaultFolder, to: crashed)
        let next = makeSession(in: crashed)
        _ = try await next.prepareRestore(from: exported, reason: "test")
        try next.finishRestore()
        #expect(try names(next) == ["Sample One"])
        #expect(try isHealthy(next))
        next.lock()
        try await next.unlock(reason: "test")
        #expect(try names(next) == ["Sample One"])
    }

    /// Out of Time Machine, for example.
    @Test func aCopyOfTheDatabaseItselfCanBeRestored() async throws {
        let (session, _) = try vaultWithABackup()
        let copy = directory.url.appending(path: "roster.sqlite")
        try FileManager.default.copyItem(at: databaseURL, to: copy)
        try await session.unlock(reason: "test")
        try add("Sample Three", to: session)
        _ = try await session.prepareRestore(from: copy, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One", "Sample Two"])
    }

    // MARK: A damaged or missing database

    @Test(arguments: DamagedPage.allCases) func aDamagedDatabaseIsSetAsideAndReplaced(page: DamagedPage) async throws {
        let (session, _) = try vaultWithABackup()
        try page.ruin(databaseURL)
        let ruined = try Data(contentsOf: databaseURL)
        // It may open, if the bad page isn't needed yet. Both cases have to work.
        try? await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One"])
        #expect(try isHealthy(session))
        if page == .first {
            let aside = try #require(setAsideFiles().first)
            #expect(aside == "roster.sqlite")
            let folder = try #require(FileManager.default.contentsOfDirectory(
                at: vaultFolder.appending(path: "Set Aside"), includingPropertiesForKeys: nil).first)
            #expect(try Data(contentsOf: folder.appending(path: aside)) == ruined)
        }
        session.lock()
        try await session.unlock(reason: "test")
        #expect(try names(session) == ["Sample One"])
    }

    @Test func aMissingDatabaseCanBeRestored() async throws {
        let (_, _) = try vaultWithABackup()
        try FileManager.default.moveItem(at: databaseURL, to: directory.url.appending(path: "lost"))
        let session = makeSession()
        guard case .onboarding = session.state else { Issue.record("Not onboarding"); return }
        let newest = try #require(session.backups.list().first)
        let summary = try await session.prepareRestore(from: newest.url, reason: "open this backup")
        #expect(summary == BackupSummary(recordCount: 2))
        #expect(keyStore.prompts.last == "open this backup")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One", "Sample Two"])
        #expect(session.backups.list().count == 1)
    }

    /// Encrypted bytes look the same whether the key is wrong or the file is ruined. A backup the key does open settles it.
    @Test func damageIsNotCalledAWrongKey() async throws {
        let (session, recoveryKey) = try vaultWithABackup()
        try DamagedPage.first.ruin(databaseURL)
        await #expect(throws: VaultError.databaseDamaged) { try await session.unlock(reason: "test") }
        guard case .locked = session.state else { Issue.record("Not locked"); return }
        #expect(throws: VaultError.databaseDamaged) { try session.recover(with: recoveryKey) }
        #expect(throws: VaultError.wrongRecoveryKey) { try session.recover(with: RecoveryKey(for: .random()).formatted) }

        // The Keychain has some other key.
        keyStore.set(bytes: try DatabaseKey.random().bytes)
        try await session.unlock(reason: "test")
        guard case .recovery = session.state else { Issue.record("Not in recovery"); return }
        #expect(throws: VaultError.databaseDamaged) { try session.recover(with: recoveryKey) }
    }

    @Test func damageThatStopsItOpeningIsReportedAsDamage() async throws {
        let (session, _) = try vaultWithABackup()
        try DamagedPage.ruin(databaseURL, page: 1)
        await #expect(throws: VaultError.databaseDamaged) { try await session.unlock(reason: "test") }
        guard case .locked = session.state else { Issue.record("Not locked"); return }
    }

    /// Opening a file that isn't there would make a new, empty one, with no word about the old records.
    @Test func aDatabaseThatVanishesWhileLockedIsNotReplacedByAnEmptyOne() async throws {
        for usesRecoveryKey in [false, true] {
            let (session, recoveryKey) = try vaultWithABackup()
            try FileManager.default.removeItem(at: databaseURL)
            if usesRecoveryKey { try session.recover(with: recoveryKey) } else { try await session.unlock(reason: "test") }
            guard case .onboarding = session.state else { Issue.record("Not onboarding"); return }
            #expect(!exists("roster.sqlite"))
            #expect(!session.backups.list().isEmpty)
        }
    }

    // MARK: Trying several

    /// Looking for the right backup means trying one after another. Each try used to push out the copy of what was there.
    @Test(arguments: [false, true]) func tryingManyBackupsKeepsWhatWasThereFirst(locksInBetween: Bool) async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        try add("Only Here", to: session)
        for _ in 1...5 {
            _ = try await session.prepareRestore(from: exported, reason: "test")
            try session.finishRestore()
            if locksInBetween {
                session.lock()
                try await session.unlock(reason: "test")
            }
        }
        session.lock()
        try await session.unlock(reason: "test")
        let copies = session.backups.list().filter(\.isBeforeRestore)
        #expect(copies.count == 1)
        _ = try await session.prepareRestore(from: #require(copies.first).url, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Only Here", "Sample One", "Sample Two"])
        #expect(setAsideFiles() == [])
    }

    @Test func aChangeSinceTheLastRestoreIsCopiedToo() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        for name in ["First Try", "Second Try"] {
            _ = try await session.prepareRestore(from: exported, reason: "test")
            try session.finishRestore()
            try add(name, to: session)
            session.lock()
            try await session.unlock(reason: "test")
        }
        _ = try await session.prepareRestore(from: exported, reason: "test")
        try session.finishRestore()
        #expect(session.backups.list().count { $0.isBeforeRestore } == 3)
    }

    /// Drew might protect an exported backup in Finder, with Get Info → Locked.
    @Test(arguments: [true, false]) func aProtectedBackupCanBeRestored(isLockedInFinder: Bool) async throws {
        let (session, _) = try vaultWithABackup()
        let path = exported.path(percentEncoded: false)
        try FileManager.default.setAttributes(isLockedInFinder ? [.immutable: true] : [.posixPermissions: 0o400], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path) }
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One"])
        try add("Can Be Changed", to: session)
        #expect(!exists("Staging"))
        session.lock()
    }

    // MARK: Another vault's backup

    /// A backup from another Mac, with "From Another Mac" in it, and the recovery key that opens it.
    private func anotherVaultsBackup() throws -> (url: URL, recoveryKey: String) {
        let other = makeSession(in: directory.url.appending(path: "Other"), keyStore: InMemoryKeyStore())
        let recoveryKey = try onboard(other)
        try add("From Another Mac", to: other)
        let url = directory.url.appending(path: "elsewhere.rosterbackup")
        try #require(other.database).writeBackup(to: url, key: #require(other.key))
        other.lock()
        return (url, recoveryKey)
    }

    /// Setting up a new Mac, then restoring the old Mac's backup before the first lock.
    @Test func theSetupKeyIsWrongAfterRestoringAnotherVault() async throws {
        let (url, recoveryKey) = try anotherVaultsBackup()
        let session = makeSession()
        let setupKey = try onboard(session)
        _ = try await session.prepareRestore(from: url, recoveryKey: recoveryKey, reason: "test")
        #expect(session.restoreChangesKey)
        try session.finishRestore()
        #expect(session.backups.list().isEmpty)
        session.lock()
        #expect(throws: VaultError.wrongRecoveryKey) { try session.recover(with: setupKey) }
        try session.recover(with: recoveryKey)
        #expect(try names(session) == ["From Another Mac"])
    }

    /// If Roster stops before the Keychain has the typed key, the records are fine and need that key.
    @Test func stoppingBeforeTheKeychainHasTheKeyIsNotDamage() async throws {
        let (url, recoveryKey) = try anotherVaultsBackup()
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        let stopped = directory.url.appending(path: "Stopped")
        let running = vaultFolder
        keyStore.runBeforeSaving { try? FileManager.default.copyItem(at: running, to: stopped) }
        let oldKey = keyStore.bytes
        _ = try await session.prepareRestore(from: url, recoveryKey: recoveryKey, reason: "test")
        try session.finishRestore()

        keyStore.set(bytes: oldKey)
        let next = makeSession(in: stopped)
        try await next.unlock(reason: "test")
        guard case .recovery = next.state else { Issue.record("It should ask for the recovery key"); return }
        try next.recover(with: recoveryKey)
        #expect(try names(next) == ["From Another Mac"])
    }

    @Test func oneRuinedBackupDoesNotSendTheRestAway() async throws {
        let (session, _) = try vaultWithABackup()
        now += 86_400
        try await session.unlock(reason: "test")
        session.lock()
        #expect(session.backups.list().count == 2)
        try DamagedPage.first.ruin(session.backups.dailyURL(for: now))
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        #expect(!session.restoreChangesKey)
        try session.finishRestore()
        #expect(session.backups.list().count == 3)
        #expect(setAsideFiles() == [])
    }

    @Test func itKnowsWhenTheKeyChanges() async throws {
        let (url, otherKey) = try anotherVaultsBackup()
        let (session, ownKey) = try vaultWithABackup()
        #expect(!session.restoreChangesKey)
        for isUnlocked in [false, true] {
            if isUnlocked { try await session.unlock(reason: "test") }
            _ = try await session.prepareRestore(from: exported, recoveryKey: ownKey, reason: "test")
            #expect(!session.restoreChangesKey)
            _ = try await session.prepareRestore(from: url, recoveryKey: otherKey, reason: "test")
            #expect(session.restoreChangesKey)
        }
        session.lock()
        #expect(!session.restoreChangesKey)
    }

    @Test func anotherVaultsBackupNeedsItsOwnRecoveryKey() async throws {
        let otherKeys = InMemoryKeyStore()
        let other = makeSession(in: directory.url.appending(path: "Other"), keyStore: otherKeys)
        let otherRecoveryKey = try onboard(other)
        try add("From Another Mac", to: other)
        let elsewhere = directory.url.appending(path: "elsewhere.rosterbackup")
        try #require(other.database).writeBackup(to: elsewhere, key: #require(other.key))

        let (session, ownRecoveryKey) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        await #expect(throws: BackupError.wrongKey) { try await session.prepareRestore(from: elsewhere, reason: "test") }
        await #expect(throws: BackupError.wrongKey) { try await session.prepareRestore(from: elsewhere, recoveryKey: ownRecoveryKey, reason: "test") }
        await #expect(throws: RecoveryKey.ParseError.self) { try await session.prepareRestore(from: elsewhere, recoveryKey: "no", reason: "test") }
        #expect(try names(session) == ["Sample One", "Sample Two"])

        let summary = try await session.prepareRestore(from: elsewhere, recoveryKey: otherRecoveryKey, reason: "test")
        #expect(summary.recordCount == 1)
        #expect(keyStore.bytes != otherKeys.bytes)
        try session.finishRestore()
        #expect(try names(session) == ["From Another Mac"])
        #expect(keyStore.bytes == otherKeys.bytes)
        // The old backups have the old key, and the new ones would replace them.
        #expect(session.backups.list().isEmpty)
        #expect(setAsideFiles().count == 2)
        session.lock()
        try await session.unlock(reason: "test")
        #expect(try names(session) == ["From Another Mac"])
    }

    @Test func withNoKeyInTheKeychainItAsksForTheRecoveryKey() async throws {
        let (_, recoveryKey) = try vaultWithABackup()
        keyStore.set(bytes: nil)
        let session = makeSession()
        await #expect(throws: BackupError.wrongKey) { try await session.prepareRestore(from: exported, reason: "test") }
        _ = try await session.prepareRestore(from: exported, recoveryKey: recoveryKey, reason: "test")
        try session.finishRestore()
        #expect(try names(session) == ["Sample One"])
        #expect(keyStore.bytes != nil)
        // The database was never opened, so nobody knows what was in it.
        #expect(setAsideFiles() == ["roster.sqlite"])
        #expect(session.backups.list().count == 1)
    }

    // MARK: Stopping

    @Test func cancelLeavesEverythingAsItWas() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        #expect(exists("Staging"))
        session.cancelRestore()
        #expect(!exists("Staging"))
        #expect(throws: VaultError.nothingToRestore) { try session.finishRestore() }
        #expect(try names(session) == ["Sample One", "Sample Two"])
        #expect(!session.backups.list().contains { $0.isBeforeRestore })
    }

    @Test func lockingCancelsARestore() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        session.lock()
        #expect(!exists("Staging"))
        #expect(throws: VaultError.nothingToRestore) { try session.finishRestore() }
        guard case .locked = session.state else { Issue.record("Not locked"); return }
    }

    @Test func lockingWhileThePromptIsOpenCancelsIt() async throws {
        let (session, _) = try vaultWithABackup()
        keyStore.whilePrompting { @MainActor in session.lock() }
        await #expect(throws: VaultError.restoreCanceled) { try await session.prepareRestore(from: exported, reason: "test") }
        #expect(!exists("Staging"))
    }

    @Test func lockingWhileTheFileIsCheckedCancelsIt() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        let preparing = Task { try await session.prepareRestore(from: exported, reason: "test") }
        while session.restoreKey == nil { await Task.yield() }
        session.lock()
        await #expect(throws: VaultError.restoreCanceled) { try await preparing.value }
        #expect(!exists("Staging"))
        #expect(throws: VaultError.nothingToRestore) { try session.finishRestore() }
    }

    /// With no safety copy, a healthy database mustn't be replaced.
    @Test func noSafetyCopyMeansNoRestore() async throws {
        let (session, _) = try vaultWithABackup()
        try await session.unlock(reason: "test")
        _ = try await session.prepareRestore(from: exported, reason: "test")
        let folder = session.backups.folder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        #expect(throws: (any Error).self) { try session.finishRestore() }
        #expect(try names(session) == ["Sample One", "Sample Two"])
        #expect(!exists("Staging"))
    }

    /// Wherever the Mac dies, the next launch has the old records or the restored ones, or can restore again.
    @Test(arguments: [true, false]) func stoppingPartwayNeverMixesThem(setsAside: Bool) async throws {
        let (session, _) = try vaultWithABackup()
        if setsAside { try await session.unlock(reason: "test"); try add("Sample Three", to: session) }
        for step in 0...4 {
            let copy = directory.url.appending(path: "Stopped-\(step)")
            try FileManager.default.copyItem(at: vaultFolder, to: copy)
            let staged = copy.appending(path: "Staging/restore.sqlite")
            try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: exported, to: staged)
            let aside = copy.appending(path: "Set Aside/1")
            try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
            let moves = VaultSession.movesToReplace(
                copy.appending(path: "roster.sqlite"), with: staged, settingAsideIn: setsAside ? aside : nil)
            #expect(moves.count == (setsAside ? 4 : 1))
            for move in moves.prefix(step) { try move.perform() }

            let next = makeSession(in: copy)
            let isMissing = if case .onboarding = next.state { true } else { false }
            if !isMissing {
                try await next.unlock(reason: "test")
                #expect(try isHealthy(next), "step \(step)")
                let found = try names(next)
                #expect(step >= moves.count ? found == ["Sample One"] : Set(found).isSuperset(of: ["Sample One", "Sample Two"]), "step \(step)")
            }
            _ = try await next.prepareRestore(from: exported, reason: "test")
            try next.finishRestore()
            #expect(try names(next) == ["Sample One"], "step \(step)")
        }
    }
}
