import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

@MainActor
struct BackupSettingsTests {
    @Test func howManyToKeepSurvivesARelaunch() throws {
        let test = try TestApp()
        #expect(test.model.settings.backupsToKeep == 14)
        test.model.setBackupsToKeep(30)
        #expect(test.model.vault.backupsToKeep == 30)
        test.relaunch()
        #expect(test.model.settings.backupsToKeep == 30)
        #expect(test.model.vault.backupsToKeep == 30)
    }

    /// A damaged setting mustn't delete backups.
    @Test func ignoresANumberThatIsNotAChoice() throws {
        let test = try TestApp(isSetUp: false)
        test.defaults.set(1, forKey: "backupsToKeep")
        #expect(AppSettings(defaults: test.defaults).backupsToKeep == 14)
    }

    /// What's still being typed has to be in the backup that locking makes.
    @Test func lockingBacksUpWhatIsBeingTyped() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        let records = try #require(test.model.records)
        #expect(try await eventually { records.rows.count == 1 })
        records.selection = [records.rows[0].id]
        #expect(try await eventually { records.detail != nil })
        records.draftNotes("half a thought")
        test.model.lock(.menu)
        let backup = try #require(test.model.vault.backups.list().first)
        test.model.panels.chooseFile = { _ in backup.url }
        try await test.model.unlock()
        let edited = try #require(test.model.records)
        _ = try edited.records.setNotes("something else", for: edited.records.rows(RecordQuery())[0].id)
        await test.model.restore.start()
        test.model.restore.confirm()
        let restored = try #require(test.model.records)
        let id = try restored.records.rows(RecordQuery())[0].id
        #expect(try restored.records.record(id: id)?.notes == "half a thought")
    }

    @Test func theWarningSurvivesARelaunchAndClearsOnceABackupWorks() async throws {
        let test = try TestApp()
        try FileManager.default.createDirectory(at: test.backupFolder, withIntermediateDirectories: true)
        func setWritable(_ isWritable: Bool) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: isWritable ? 0o700 : 0o500], ofItemAtPath: test.backupFolder.path(percentEncoded: false))
        }
        try setWritable(false)
        defer { try? setWritable(true) }
        test.relaunch()
        #expect(test.model.settings.lastBackupFailure == .other)
        try await test.model.unlock()
        #expect(throws: (any Error).self) { try test.model.backUpNow() }
        try setWritable(true)
        try test.model.backUpNow()
        #expect(test.model.settings.lastBackupFailure == nil)
        #expect(test.model.vault.backups.list().count == 1)
        test.model.lock(.menu)
    }

    @Test func backUpNowMakesABackup() async throws {
        let test = try TestApp()
        let records = try #require(test.model.records)
        #expect(test.model.vault.backups.list().isEmpty)
        try test.add("Sample Person")
        test.model.backUpFromMenu()
        let made = try #require(test.model.vault.backups.list().first)
        #expect(records.sheet == .backedUp(made.madeText) && records.problem == nil)
        let window = TestWindow(SheetView(sheet: .backedUp(made.madeText), records: records))
        #expect(try await eventually { window.shows("Roster Is Backed Up") && window.shows(made.madeText) })
        window.close()

        // What's open stays open. ⌘ keys reach the menu bar even then.
        records.sheet = .sort
        test.model.backUpFromMenu()
        #expect(records.sheet == .sort)
        records.sheet = nil

        // If it can't be made, it says why.
        let folder = test.backupFolder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        try test.add("Sample Two")
        test.model.backUpFromMenu()
        #expect(records.sheet == nil)
        #expect(records.problem == "Roster’s last backup didn’t work. Check that your Mac has free space, then choose File → Back Up Now.")
    }

    @Test func exportingAsksWhereAndSaysHowItWent() async throws {
        let test = try TestApp()
        let url = test.folder.appending(path: "chosen.rosterbackup")
        var suggested = ""
        test.model.panels.chooseDestination = { suggested = $0; return url }
        #expect(await test.model.exportByAsking() == .done)
        #expect(suggested == "Roster \(Timestamp.day(from: .now)).rosterbackup")
        #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        test.model.panels.chooseDestination = { _ in test.folder.appending(path: "nowhere/x.rosterbackup") }
        #expect(await test.model.exportByAsking() == .failed("Roster couldn’t export the backup. Check that the disk is connected and has free space, then try again."))
        test.model.panels.chooseDestination = { _ in nil }
        #expect(await test.model.exportByAsking() == nil)
        test.model.lock(.menu)
    }

    /// Free space has nothing to do with it, and restoring is what helps.
    @Test func damageIsCalledDamage() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        test.relaunch()
        try await test.ruinTheRecords()
        try await test.model.unlock()
        test.model.panels.chooseDestination = { _ in test.folder.appending(path: "chosen.rosterbackup") }
        #expect(await test.model.exportByAsking() == .failed("Roster’s data file is damaged, so it can’t be exported. Restore a backup instead."))
        #expect(throws: (any Error).self) { try test.model.backUpNow() }
        test.relaunch()
        let failure = try #require(test.model.settings.lastBackupFailure)
        #expect(failure == .damaged)
        #expect(failure.warning.contains("damaged") && failure.warning.contains("Restore a backup") && !failure.warning.contains("free space"))
        #expect(failure.settingsText.contains("damaged"))
        #expect(BackupFailure.other.warning.contains("free space"))

        // Once a good backup is in its place, nothing is damaged any more.
        let good = try #require(test.model.vault.backups.list().first).url
        test.model.panels.chooseFile = { _ in good }
        try await test.model.unlock()
        await test.model.restore.start()
        guard case .confirm(let question) = test.model.restore.step else { Issue.record("No question"); return }
        #expect(question.details.contains { $0.hasSuffix("Roster moves their damaged file to its Set Aside folder, next to Backups.") })
        test.model.restore.confirm()
        #expect(try test.names() == ["Sample One"])
        #expect(test.model.settings.lastBackupFailure == nil)
        test.model.lock(.menu)
        #expect(test.model.settings.lastBackupFailure == nil)
    }

    @Test func saysWhenTheLastBackupWasMade() throws {
        let test = try TestApp()
        try test.model.backUpNow()
        test.model.lock(.menu)
        let backup = try #require(test.model.vault.backups.list().first)
        #expect(backup.madeText.localizedCaseInsensitiveContains("today"))
    }
}
