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
        #expect(test.model.settings.lastBackupFailed)
        try await test.model.unlock()
        #expect(throws: (any Error).self) { try test.model.backUpNow() }
        try setWritable(true)
        try test.model.backUpNow()
        #expect(!test.model.settings.lastBackupFailed)
        #expect(test.model.vault.backups.list().count == 1)
        test.model.lock(.menu)
    }

    @Test func exportingAsksWhereAndSaysHowItWent() async throws {
        let test = try TestApp()
        let url = test.folder.appending(path: "chosen.rosterbackup")
        var suggested = ""
        test.model.panels.chooseDestination = { suggested = $0; return url }
        #expect(await test.model.exportByAsking() == true)
        #expect(suggested == "Roster \(Timestamp.day(from: .now)).rosterbackup")
        #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        test.model.panels.chooseDestination = { _ in test.folder.appending(path: "nowhere/x.rosterbackup") }
        #expect(await test.model.exportByAsking() == false)
        test.model.panels.chooseDestination = { _ in nil }
        #expect(await test.model.exportByAsking() == nil)
        test.model.lock(.menu)
    }

    @Test func saysWhenTheLastBackupWasMade() throws {
        let test = try TestApp()
        try test.model.backUpNow()
        test.model.lock(.menu)
        let backup = try #require(test.model.vault.backups.list().first)
        #expect(backup.madeText.localizedCaseInsensitiveContains("today"))
    }
}
