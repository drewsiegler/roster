import AppKit
import Observation
import os
import RosterKit

/// Everything the app's windows share.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let vault: VaultSession
    let protection: ScreenShareProtection
    let secretPasteboard = SecretPasteboard()
    /// What the main window shows. It only exists while Roster is unlocked.
    private(set) var records: RecordsModel?
    let panels = FilePanels()
    /// Drew's Obsidian vault.
    let wiki: WikiVault
    /// The questions about restoring a backup.
    @ObservationIgnored private(set) lazy var restore = RestoreModel(app: self)

    @ObservationIgnored private let undoneText = UndoneTextReporter()
    @ObservationIgnored private let quietTyping = QuietTyping()
    @ObservationIgnored private let textMenus = TextMenus()
    @ObservationIgnored private let keyStore: KeychainKeyStore
    @ObservationIgnored private var lockMonitor: LockMonitor?
    private static let logger = Logger(subsystem: "io.github.drewsiegler.roster", category: "lock")

    /// - Parameter vault: Only tests pass one.
    init(settings: AppSettings = AppSettings(), vault: VaultSession? = nil) {
        self.settings = settings
        wiki = WikiVault(settings: settings)
        // Debug and Release have different bundle IDs, so each has its own Keychain item and database.
        keyStore = KeychainKeyStore(service: Bundle.main.bundleIdentifier ?? "io.github.drewsiegler.roster")
        self.vault = vault ?? VaultSession(
            databaseURL: .applicationSupportDirectory.appending(path: "Roster/roster.sqlite"), keyStore: keyStore,
            backupsToKeep: settings.backupsToKeep, lastBackupFailure: settings.lastBackupFailure)
        protection = ScreenShareProtection(isOn: settings.hidesFromScreenSharing)
        lockMonitor = LockMonitor(timeout: .seconds(settings.idleMinutes * 60)) { [weak self] reason in
            self?.lock(reason)
            if reason == .quitting { self?.secretPasteboard.clear() }
        }
    }

    var isUnlocked: Bool {
        if case .unlocked = vault.state { true } else { false }
    }

    /// False while the main window is asking something else, or has nothing to ask about.
    var canAskInMainWindow: Bool { restore.step == nil && records.map { $0.sheet == nil } ?? false }

    /// The same for the menu bar, which also waits for a sheet in Settings. Otherwise ⌘N there would add a record in the
    /// window behind it.
    var canActFromMenus: Bool { canAskInMainWindow && records?.linkTypes.sheet == nil && records?.ladders.sheet == nil && records?.columnSettings.question == nil }

    func lock(_ reason: LockReason) {
        // Says only which trigger it was, so a test run can be checked against the log.
        if isUnlocked { Self.logger.notice("Locking: \(reason.rawValue, privacy: .public)") }
        // Saves what's being typed, so it has to come before the database closes.
        records?.close()
        records = nil
        panels.cancel()
        restore.cancel()
        vault.lock()
        rememberBackupResult()
    }

    /// Puts a checked backup in place of the records, and opens it.
    func finishRestore() throws {
        // Saves what's being typed, so it's in the copy Roster keeps. The undo history goes too.
        records?.close()
        records = nil
        defer {
            if isUnlocked { openRecords() }
            rememberBackupResult()
        }
        try vault.finishRestore()
    }

    func backUpNow() throws {
        records?.saveDrafts()
        defer { rememberBackupResult() }
        try vault.backUpNow()
    }

    /// File → Back Up Now. It says how that went, because nothing else shows it there.
    func backUpFromMenu() {
        guard canAskInMainWindow else { return }
        do {
            try backUpNow()
            if let made = vault.backups.list().first(where: { !$0.isBeforeRestore }) { records?.sheet = .backedUp(made.madeText) }
        } catch {
            records?.problem = (vault.lastBackupFailure ?? .other).warning
        }
    }

    /// File → Import CSV…
    func importByAsking() async {
        guard canAskInMainWindow, let url = await panels.chooseSpreadsheet() else { return }
        await records?.startImport([url])
    }

    /// File → Import vCards…
    func importCardsByAsking() async {
        guard canAskInMainWindow else { return }
        let urls = await panels.chooseCards()
        guard !urls.isEmpty else { return }
        await records?.startImport(urls)
    }

    /// File → Log an Email…
    func logEmailByAsking() async {
        guard canAskInMainWindow, let url = await panels.chooseEmail() else { return }
        await records?.logEmail([url])
    }

    func exportBackup(to url: URL) async throws {
        records?.saveDrafts()
        try await vault.exportBackup(to: url)
    }

    func setBackupsToKeep(_ count: Int) {
        settings.backupsToKeep = count
        vault.backupsToKeep = count
    }

    private func rememberBackupResult() {
        if settings.lastBackupFailure != vault.lastBackupFailure { settings.lastBackupFailure = vault.lastBackupFailure }
    }

    private func openRecords() {
        if case .unlocked(let database) = vault.state { records = RecordsModel(database: database, goingCold: settings.goingCold) }
        records?.onGoingColdChange = { [weak self] in self?.setGoingCold($0) }
        records?.backUp = { [weak self] in try self?.backUpNow() }
        records?.confirmPresence = { [weak self] reason in
            guard let vault = self?.vault else { return false }
            do {
                try await vault.confirmPresence(reason: reason)
                return true
            } catch {
                return false
            }
        }
        records?.wiki = wiki
        records?.chooseWiki = { [weak self] in await self?.panels.chooseWiki() }
        records?.openURL = { NSWorkspace.shared.open($0) }
        records?.chooseExportFile = { [weak self] name, type in await self?.panels.chooseExport(name, type) }
        // The time spent locked shouldn't count toward the next idle lock.
        lockMonitor?.restart()
    }

    func recover(with text: String) throws {
        try vault.recover(with: text)
        openRecords()
    }

    func finishOnboarding(confirmation: String) throws {
        try vault.finishOnboarding(confirmation: confirmation)
        openRecords()
    }

    func setGoingCold(_ goingCold: GoingCold) {
        settings.goingCold = goingCold
        records?.goingCold = goingCold
    }

    func setIdleMinutes(_ minutes: Int) {
        settings.idleMinutes = minutes
        lockMonitor?.timeout = .seconds(minutes * 60)
    }

    func setHidesFromScreenSharing(_ hides: Bool) {
        settings.hidesFromScreenSharing = hides
        protection.isOn = hides
    }

    func unlock() async throws {
        try await vault.unlock(reason: "unlock your records")
        openRecords()
    }

    #if DEBUG
    /// Pretends the Keychain was reset, to try out the recovery key.
    func deleteKeychainItemAndLock() {
        try? keyStore.deleteKey()
        lock(.menu)
    }

    /// Ruins the test database, to try out restoring.
    func damageDatabaseAndLock() {
        lock(.menu)
        try? vault.damageDatabase()
    }

    /// Goes back to the welcome screen with nothing set up. The old test vault is moved aside, not deleted.
    func startOver() {
        secretPasteboard.clear()
        records?.close()
        records = nil
        do {
            try vault.startOver()
            Self.logger.notice("Started over.")
        } catch {
            Self.logger.error("Couldn't start over.")
        }
    }
    #endif
}
