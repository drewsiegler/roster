import Foundation
import GRDB
import Testing
@testable import RosterKit

@MainActor
struct VaultSessionTests {
    private let directory: TemporaryDirectory
    private let store = InMemoryKeyStore()
    private var databaseURL: URL { directory.url.appending(path: "Vault/roster.sqlite") }

    init() throws {
        directory = try TemporaryDirectory()
    }

    private func makeSession() -> VaultSession {
        VaultSession(databaseURL: databaseURL, keyStore: store)
    }

    /// Goes through onboarding, writes a row, and locks. Returns the recovery key Drew would have saved.
    private func setUpVault() throws -> String {
        let session = makeSession()
        let recoveryKey = try onboard(session)
        try #require(session.database).pool.write { try $0.execute(sql: "CREATE TABLE sample (body TEXT); INSERT INTO sample VALUES ('kept')") }
        session.lock()
        return recoveryKey.formatted
    }

    private func onboard(_ session: VaultSession) throws -> RecoveryKey {
        try session.beginOnboarding()
        let recoveryKey = try #require(session.pendingRecoveryKey)
        try session.finishOnboarding(confirmation: recoveryKey.groups.suffix(2).joined(separator: "-"))
        return recoveryKey
    }

    private func savedRow(_ session: VaultSession) throws -> String? {
        try #require(session.database).pool.read { try String.fetchOne($0, sql: "SELECT body FROM sample") }
    }

    // MARK: Onboarding

    @Test func aFreshInstallStartsWithOnboarding() {
        #expect(makeSession().state.name == "onboarding")
    }

    @Test func onboardingCreatesTheVaultOnlyAfterTheRecoveryKeyIsConfirmed() throws {
        let session = makeSession()
        try session.beginOnboarding()
        let recoveryKey = try #require(session.pendingRecoveryKey)

        #expect(throws: VaultError.notConfirmed) { try session.finishOnboarding(confirmation: "0000-0000") }
        #expect(session.state.name == "onboarding")
        #expect(store.bytes == nil)
        #expect(!FileManager.default.fileExists(atPath: databaseURL.path(percentEncoded: false)))

        try session.finishOnboarding(confirmation: recoveryKey.groups.suffix(2).joined())
        #expect(session.state.name == "unlocked")
        #expect(session.pendingRecoveryKey == nil)
        #expect(try store.bytes == RecoveryKey.databaseKey(from: recoveryKey.formatted).bytes)
    }

    @Test func lockingDuringOnboardingDropsTheKeyAndStartsOver() throws {
        let session = makeSession()
        try session.beginOnboarding()
        let first = try #require(session.pendingRecoveryKey)
        session.lock()
        #expect(session.state.name == "onboarding")
        #expect(session.pendingRecoveryKey == nil)
        #expect(session.onboardingWasInterrupted)
        #expect(throws: VaultError.notConfirmed) {
            try session.finishOnboarding(confirmation: first.groups.suffix(2).joined())
        }
        try session.beginOnboarding()
        #expect(try #require(session.pendingRecoveryKey).formatted != first.formatted)
    }

    @Test func anEmptyFileLeftByACrashDoesNotCountAsADatabase() throws {
        try FileManager.default.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: databaseURL)
        #expect(makeSession().state.name == "onboarding")
    }

    // MARK: Unlocking and locking

    @Test func startsLockedOnceAVaultExists() throws {
        _ = try onboard(makeSession())
        #expect(makeSession().state.name == "locked")
        #expect(store.prompts.isEmpty)
    }

    @Test func unlocksWithTheStoredKey() async throws {
        _ = try setUpVault()
        let session = makeSession()
        try await session.unlock(reason: "open Roster")
        #expect(try savedRow(session) == "kept")
        #expect(store.prompts == ["open Roster"])
    }

    @Test func lockingClosesTheDatabaseAndLetsGoOfIt() async throws {
        _ = try setUpVault()
        let session = makeSession()
        try await session.unlock(reason: "")
        let pool = try #require(session.database).pool
        weak let database = session.database
        let key = try #require(session.key)

        session.lock()

        #expect(session.state.name == "locked")
        #expect(database == nil)
        #expect(throws: DatabaseKey.Wiped.self) { try key.bytes }
        #expect(throws: DatabaseError.self) { try pool.read { try Int.fetchOne($0, sql: "SELECT 1") } }
    }

    @Test func cancelingThePromptStaysLocked() async throws {
        _ = try setUpVault()
        store.failLoading(with: .canceled)
        let session = makeSession()
        await #expect(throws: KeyStoreError.canceled) { try await session.unlock(reason: "") }
        #expect(session.state.name == "locked")
        store.failLoading(with: nil)
        try await session.unlock(reason: "")
        #expect(session.state.name == "unlocked")
    }

    /// If the Mac goes to sleep with the Touch ID prompt up, a late answer must not unlock the app.
    @Test func lockingWhileThePromptIsOpenWins() async throws {
        _ = try setUpVault()
        let session = makeSession()
        store.whilePrompting { await session.lock() }
        try await session.unlock(reason: "")
        #expect(session.state.name == "locked")
        #expect(session.key == nil)
    }

    // MARK: Recovery

    @Test func aMissingKeyAsksForTheRecoveryKeyAndNeverMakesANewOne() throws {
        _ = try setUpVault()
        try store.deleteKey()
        let before = try Data(contentsOf: databaseURL)
        let session = makeSession()
        #expect(session.state.name == "recovery")
        #expect(throws: VaultError.self) { try session.beginOnboarding() }
        #expect(session.pendingRecoveryKey == nil)
        #expect(store.bytes == nil)
        #expect(try Data(contentsOf: databaseURL) == before)
    }

    @Test func theRecoveryKeyUnlocksAndStoresTheKeyAgain() async throws {
        let saved = try setUpVault()
        let originalKey = store.bytes
        try store.deleteKey()
        let session = makeSession()
        try session.recover(with: saved)
        #expect(try savedRow(session) == "kept")
        #expect(store.bytes == originalKey)
        session.lock()
        try await session.unlock(reason: "")
        #expect(try savedRow(session) == "kept")
    }

    @Test func theRecoveryKeyWorksFromTheLockScreenToo() throws {
        let saved = try setUpVault()
        let session = makeSession()
        #expect(session.state.name == "locked")
        try session.recover(with: saved)
        #expect(session.state.name == "unlocked")
    }

    @Test func someOtherRecoveryKeyIsRefused() throws {
        _ = try setUpVault()
        try store.deleteKey()
        let session = makeSession()
        let other = try RecoveryKey(for: .random()).formatted
        #expect(throws: VaultError.wrongRecoveryKey) { try session.recover(with: other) }
        #expect(session.state.name == "recovery")
        #expect(store.bytes == nil)
        #expect(throws: RecoveryKey.ParseError.wrongLength) { try session.recover(with: "DC8F") }
    }

    @Test func theWrongKeyInTheKeychainLeadsToRecovery() async throws {
        let saved = try setUpVault()
        store.set(bytes: Data(repeating: 1, count: 32))
        let session = makeSession()
        try await session.unlock(reason: "")
        #expect(session.state.name == "recovery")
        try session.recover(with: saved)
        #expect(try savedRow(session) == "kept")
    }

    @Test func aKeyThatVanishesWhileLockedLeadsToRecovery() async throws {
        _ = try setUpVault()
        let session = makeSession()
        try store.deleteKey()
        try await session.unlock(reason: "")
        #expect(session.state.name == "recovery")
    }

    @Test func stillOpensWhenTheKeychainRefusesToSave() throws {
        let saved = try setUpVault()
        try store.deleteKey()
        store.failSaving(with: .failed(-25291))
        let session = makeSession()
        try session.recover(with: saved)
        #expect(session.state.name == "unlocked")
        #expect(session.keychainSaveFailed)
    }

    // MARK: Starting over (Debug only)

    @Test func startingOverMovesTheOldVaultAsideAndReturnsToOnboarding() throws {
        _ = try setUpVault()
        let oldDatabase = try Data(contentsOf: databaseURL)
        try store.deleteKey()
        let session = makeSession()
        #expect(session.state.name == "recovery")

        try session.startOver()

        #expect(session.state.name == "onboarding")
        #expect(!session.onboardingWasInterrupted)
        #expect(store.bytes == nil)
        let folders = try FileManager.default.contentsOfDirectory(at: directory.url, includingPropertiesForKeys: nil)
        let aside = try #require(folders.first { $0.lastPathComponent.hasPrefix("Vault-old-") })
        #expect(try Data(contentsOf: aside.appending(path: "roster.sqlite")) == oldDatabase)

        _ = try onboard(session)
        #expect(session.state.name == "unlocked")
    }

    @Test func startingOverWorksWhileUnlockedAndWithNoVaultAtAll() throws {
        let session = makeSession()
        try session.startOver()
        #expect(session.state.name == "onboarding")
        _ = try onboard(session)
        try session.startOver()
        #expect(session.state.name == "onboarding")
        #expect(session.key == nil)
        #expect(store.bytes == nil)
    }

    // MARK: Showing the recovery key again

    @Test func showingTheRecoveryKeyPromptsEveryTime() async throws {
        let saved = try setUpVault()
        let session = makeSession()
        await #expect(throws: VaultError.notUnlocked) { try await session.revealRecoveryKey(reason: "show") }
        try await session.unlock(reason: "open")
        for _ in 0..<2 { #expect(try await session.revealRecoveryKey(reason: "show").formatted == saved) }
        #expect(store.prompts == ["open", "show", "show"])
    }

    /// Every export is plaintext, so it asks for Touch ID even though Roster is unlocked.
    @Test func anExportAsksForTouchIDEvenWhenUnlocked() async throws {
        _ = try setUpVault()
        let session = makeSession()
        await #expect(throws: VaultError.notUnlocked) { try await session.confirmPresence(reason: "export") }
        try await session.unlock(reason: "open")
        try await session.confirmPresence(reason: "export")
        #expect(store.prompts == ["open", "export"])
        store.failLoading(with: .canceled)
        await #expect(throws: KeyStoreError.canceled) { try await session.confirmPresence(reason: "export") }
    }

    @Test func lockingWhileAnExportPromptsWins() async throws {
        _ = try setUpVault()
        let session = makeSession()
        try await session.unlock(reason: "")
        store.whilePrompting { await session.lock() }
        await #expect(throws: VaultError.notUnlocked) { try await session.confirmPresence(reason: "export") }
    }

    @Test func lockingWhileShowingTheRecoveryKeyPromptsWins() async throws {
        _ = try setUpVault()
        let session = makeSession()
        try await session.unlock(reason: "")
        store.whilePrompting { await session.lock() }
        await #expect(throws: VaultError.notUnlocked) { try await session.revealRecoveryKey(reason: "show") }
    }
}

extension VaultSession {
    var database: AppDatabase? {
        if case .unlocked(let database) = state { database } else { nil }
    }
}

extension VaultSession.State {
    var name: String {
        switch self {
        case .onboarding: "onboarding"
        case .locked: "locked"
        case .recovery: "recovery"
        case .unlocked: "unlocked"
        }
    }
}
