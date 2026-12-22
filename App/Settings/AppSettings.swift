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
        static let coldLevel = "goingColdLevel"
        static let coldDays = "goingColdDays"
        static let wikiBookmark = "wikiBookmark"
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

    var goingCold: GoingCold {
        didSet {
            defaults.set(goingCold.minimumRank, forKey: Key.coldLevel)
            defaults.set(goingCold.days, forKey: Key.coldDays)
        }
    }

    /// Where Drew's Obsidian vault is. Only `WikiVault` uses it.
    var wikiBookmark: Data? {
        didSet { defaults.set(wikiBookmark, forKey: Key.wikiBookmark) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedMinutes = defaults.integer(forKey: Key.idleMinutes)
        idleMinutes = Self.idleMinuteChoices.contains(savedMinutes) ? savedMinutes : Self.defaultIdleMinutes
        hidesFromScreenSharing = defaults.object(forKey: Key.hidesFromScreenSharing) as? Bool ?? true
        let savedBackups = defaults.integer(forKey: Key.backupsToKeep)
        backupsToKeep = Self.backupChoices.contains(savedBackups) ? savedBackups : Self.defaultBackups
        wikiBookmark = defaults.data(forKey: Key.wikiBookmark)
        goingCold = GoingCold()
        let savedLevel = defaults.integer(forKey: Key.coldLevel), savedDays = defaults.integer(forKey: Key.coldDays)
        if savedLevel > 0 { goingCold.minimumRank = savedLevel }
        if GoingCold.dayChoices.contains(savedDays) { goingCold.days = savedDays }
        lastBackupFailure = defaults.string(forKey: Key.lastBackupFailure).map { BackupFailure(rawValue: $0) ?? .other }
    }
}
