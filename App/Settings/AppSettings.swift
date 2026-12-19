import Foundation
import Observation
import RosterKit

/// Settings kept in UserDefaults. Nothing about Drew's records may ever go here.
@MainActor
@Observable
final class AppSettings {
    static let idleMinuteChoices = [1, 2, 5, 10, 15, 30]
    private static let defaultIdleMinutes = 5
    static let backupChoices = [7, 14, 30, 90]
    private static let defaultBackups = 14

    private enum Key {
        static let idleMinutes = "idleMinutes"
        static let hidesFromScreenSharing = "hidesFromScreenSharing"
        static let backupsToKeep = "backupsToKeep"
        static let lastBackupFailure = "lastBackupFailure"
    }

    var idleMinutes: Int {
        didSet { defaults.set(idleMinutes, forKey: Key.idleMinutes) }
    }

    var hidesFromScreenSharing: Bool {
        didSet { defaults.set(hidesFromScreenSharing, forKey: Key.hidesFromScreenSharing) }
    }

    /// How many days' backups to keep.
    var backupsToKeep: Int {
        didSet { defaults.set(backupsToKeep, forKey: Key.backupsToKeep) }
    }

    /// Kept here so the warning is still there after Roster quits.
    var lastBackupFailure: BackupFailure? {
        didSet { defaults.set(lastBackupFailure?.rawValue, forKey: Key.lastBackupFailure) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedMinutes = defaults.integer(forKey: Key.idleMinutes)
        idleMinutes = Self.idleMinuteChoices.contains(savedMinutes) ? savedMinutes : Self.defaultIdleMinutes
        hidesFromScreenSharing = defaults.object(forKey: Key.hidesFromScreenSharing) as? Bool ?? true
        let savedBackups = defaults.integer(forKey: Key.backupsToKeep)
        backupsToKeep = Self.backupChoices.contains(savedBackups) ? savedBackups : Self.defaultBackups
        lastBackupFailure = defaults.string(forKey: Key.lastBackupFailure).map { BackupFailure(rawValue: $0) ?? .other }
    }
}
