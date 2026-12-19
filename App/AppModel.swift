import AppKit
import Observation
import RosterKit

/// Everything the app's windows share.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let vault: VaultSession
    let protection: ScreenShareProtection
    let secretPasteboard = SecretPasteboard()

    @ObservationIgnored private let keyStore: KeychainKeyStore
    @ObservationIgnored private var lockMonitor: LockMonitor?

    init() {
        let settings = AppSettings()
        self.settings = settings
        // Debug and Release have different bundle IDs, so each has its own Keychain item and database.
        keyStore = KeychainKeyStore(service: Bundle.main.bundleIdentifier ?? "io.github.drewsiegler.roster")
        vault = VaultSession(
            databaseURL: .applicationSupportDirectory.appending(path: "Roster/roster.sqlite"), keyStore: keyStore)
        protection = ScreenShareProtection(isOn: settings.hidesFromScreenSharing)
        lockMonitor = LockMonitor(timeout: .seconds(settings.idleMinutes * 60)) { [weak self] reason in
            self?.vault.lock()
            if reason == .quitting { self?.secretPasteboard.clear() }
        }
    }

    var isUnlocked: Bool {
        if case .unlocked = vault.state { true } else { false }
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
        // The time spent locked shouldn't count toward the next idle lock.
        lockMonitor?.restart()
    }

    #if DEBUG
    /// Pretends the Keychain was reset, to try out the recovery key.
    func deleteKeychainItemAndLock() {
        try? keyStore.deleteKey()
        vault.lock()
    }
    #endif
}
