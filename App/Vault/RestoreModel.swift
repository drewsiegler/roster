import Foundation
import Observation
import RosterKit

/// The questions about restoring a backup, whether Roster is unlocked, locked, or has no database at all.
@MainActor
@Observable
final class RestoreModel {
    enum Step: Equatable {
        case checking
        /// The key Roster has doesn't open this backup.
        case needsKey
        case confirm(Question)
        case failed(String)
    }

    struct Question: Equatable {
        let backupCount: Int
        let made: Date
        /// How many records Roster has now. Nil if they can't be counted, because the database isn't open.
        let currentCount: Int?
        let keyWasTyped: Bool
        /// The backup has another key than what's in Roster now, which can't stay in the Backups folder with it.
        let changesKey: Bool
        /// What's in Roster now can't be copied, so its file is kept as it is.
        let isDamaged: Bool
    }

    /// What's being asked. Nil when nothing is being restored.
    private(set) var step: Step?
    /// What went wrong with the last recovery key.
    private(set) var message: String?

    private unowned let app: AppModel
    private var url: URL?
    /// Goes up on every cancel, so a file picked just as Roster locks doesn't count.
    private var cancels = 0

    init(app: AppModel) {
        self.app = app
    }

    /// Asks for a file, starting in the Backups folder. `recoveryKey` is one Drew has typed already.
    func start(recoveryKey: String? = nil) async {
        guard step == nil else { return }
        let cancelsBefore = cancels
        guard let url = await app.panels.chooseFile(app.vault.backups.folder), cancels == cancelsBefore, step == nil else { return }
        self.url = url
        await check(recoveryKey: recoveryKey)
    }

    func submit(recoveryKey: String) async {
        guard step == .needsKey else { return }
        await check(recoveryKey: recoveryKey)
    }

    func confirm() {
        guard case .confirm = step else { return }
        do {
            try app.finishRestore()
            step = nil
        } catch {
            step = .failed(app.isUnlocked
                ? "Roster couldn’t save a copy of your records, so it didn’t restore the backup. Check that your Mac has free space, then try again."
                : "Roster couldn’t finish restoring. It didn’t delete anything. Try again, or try another backup.")
        }
    }

    func cancel() {
        cancels += 1
        guard step != nil else { return }
        step = nil
        message = nil
        url = nil
        app.vault.cancelRestore()
    }

    private func check(recoveryKey: String?) async {
        guard let url else { return }
        step = .checking
        message = nil
        do {
            let summary = try await app.vault.prepareRestore(from: url, recoveryKey: recoveryKey, reason: "restore a backup")
            guard step == .checking else { return }
            let made = (try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)))?[.modificationDate] as? Date
            let current = if case .unlocked(let database) = app.vault.state { try? database.recordCount() } else { Int?.none }
            step = .confirm(Question(
                backupCount: summary.recordCount, made: made ?? .now, currentCount: current, keyWasTyped: recoveryKey != nil,
                changesKey: app.vault.restoreChangesKey, isDamaged: app.vault.lastBackupFailure == .damaged))
        } catch VaultError.restoreCanceled {
            if step == .checking { step = nil }
        } catch let error as BackupError where error == .wrongKey {
            guard step == .checking else { return }
            step = .needsKey
            if recoveryKey != nil {
                message = "That recovery key doesn’t open this file. Check that it’s a Roster backup, and that it’s the key you saved with it."
            }
        } catch is RecoveryKey.ParseError where recoveryKey != nil {
            guard step == .checking else { return }
            step = .needsKey
            message = "There’s a typo somewhere. Check it against the key you saved."
        } catch is KeyStoreError {
            // Drew closed the Touch ID prompt, or it isn't working. That says nothing about the file.
            if step == .checking { step = .needsKey }
        } catch {
            guard step == .checking else { return }
            step = .failed(Self.message(for: error))
        }
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case BackupError.damaged: "That backup is damaged. Try another one."
        case BackupError.notABackup: "That file isn’t a Roster backup. Choose one that ends in .rosterbackup."
        case BackupError.newerVersion: "That backup is from a newer version of Roster. Update Roster first."
        default: "Roster couldn’t read that file. Check that the disk it’s on is connected and your Mac has free space, then try again."
        }
    }
}

extension RestoreModel.Question {
    var title: String { "Restore the backup from \(made.formatted(date: .long, time: .shortened))?" }

    var details: [String] {
        let records = { (count: Int) in count == 1 ? "1 record" : "\(count.formatted()) records" }
        let setAside = "to its Set Aside folder, next to Backups"
        var lines = ["It has \(records(backupCount))."]
        if let currentCount {
            let replaces = "It replaces the \(records(currentCount)) in Roster now."
            if changesKey {
                lines.append("\(replaces) Roster moves a copy of those, and your older backups, \(setAside).")
            } else if isDamaged {
                lines.append("\(replaces) Roster moves their damaged file \(setAside).")
            } else {
                lines.append("\(replaces) Roster keeps a copy of those in its Backups folder.")
            }
        } else if changesKey {
            lines.append("Roster moves its old data file, if there is one, and your older backups \(setAside).")
        } else {
            lines.append("If there’s an old data file that can’t be opened, Roster sets it aside and doesn’t delete it.")
        }
        if keyWasTyped { lines.append("From then on, Roster’s recovery key is the one you just typed.") }
        if changesKey { lines.append("Keep your old recovery key too. Only that one opens what’s set aside.") }
        return lines
    }
}
