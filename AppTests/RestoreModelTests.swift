import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

@MainActor
struct RestoreModelTests {
    private func question(_ restore: RestoreModel) -> RestoreModel.Question? {
        if case .confirm(let question) = restore.step { question } else { nil }
    }

    private func ruin(_ url: URL) throws {
        let file = try FileHandle(forUpdating: url)
        try file.seek(toOffset: 50)
        try file.write(contentsOf: Data(repeating: 7, count: 64))
        try file.close()
    }

    @Test func restoresWhileUnlocked() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        try await test.export()
        try test.add("Sample Two")
        let old = try #require(test.model.records)
        let undo = UndoManager()
        old.undoManager = undo
        undo.registerUndo(withTarget: undo) { _ in }
        #expect(undo.canUndo)
        await test.model.restore.start()
        let asked = try #require(question(test.model.restore))
        #expect(asked.details == ["It has 1 record.", "It replaces the 2 records in Roster now. Roster keeps a copy of those in its Backups folder."])
        #expect(asked.title.contains(Date.now.formatted(date: .long, time: .omitted)))
        #expect(try test.names() == ["Sample One", "Sample Two"])

        test.model.restore.confirm()
        #expect(test.model.restore.step == nil)
        #expect(try test.names() == ["Sample One"])
        // A new model, so nothing typed or undone belongs to the old records.
        let records = try #require(test.model.records)
        #expect(records !== old)
        #expect(!undo.canUndo)
        #expect(try await eventually { records.rows.map(\.name) == ["Sample One"] })
        test.model.lock(.menu)
    }

    /// Restoring while unlocked swaps the records under a window that stays open.
    @Test func theWindowWorksAfterARestore() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        try await test.export()
        try test.add("Sample Two")
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: VaultView().environment(test.model).frame(width: 1100, height: 600)))
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        func find(_ view: NSView?) -> RecordTableView? { view as? RecordTableView ?? view?.subviews.lazy.compactMap(find).first }
        #expect(try await eventually { find(window.contentView)?.numberOfRows == 2 })
        await test.model.restore.start()
        test.model.restore.confirm()
        #expect(try await eventually { find(window.contentView)?.numberOfRows == 1 })

        let records = try #require(test.model.records)
        let table = try #require(find(window.contentView))
        let controller = try #require(table.delegate as? RecordTableController)
        #expect(controller.records === records)
        table.selectRowIndexes([0], byExtendingSelection: false)
        #expect(try await eventually { records.detail?.name == "Sample One" })
        controller.open(row: 0, column: table.column(withIdentifier: .init("name")))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText("Typed After", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        test.model.lock(.menu)
        try await test.model.unlock()
        #expect(try test.names() == ["Typed After"])
        test.model.lock(.menu)
        window.close()
    }

    @Test func cancelingChangesNothing() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        try await test.export()
        try test.add("Sample Two")
        await test.model.restore.start()
        test.model.restore.cancel()
        #expect(test.model.restore.step == nil)
        test.model.restore.confirm()
        #expect(try test.names() == ["Sample One", "Sample Two"])
        test.model.panels.chooseFile = { _ in nil }
        await test.model.restore.start()
        #expect(test.model.restore.step == nil)
        test.model.lock(.menu)
    }

    @Test func lockingClosesTheQuestion() async throws {
        let test = try TestApp()
        try await test.export()
        await test.model.restore.start()
        #expect(question(test.model.restore) != nil)
        test.model.lock(.idle)
        #expect(test.model.restore.step == nil)
        test.model.restore.confirm()
        #expect(!test.model.isUnlocked)
    }

    /// Roster locks while the open panel is up. What Drew picks after that doesn't count.
    @Test func lockingWhileChoosingAFileStopsThere() async throws {
        let test = try TestApp()
        let url = try await test.export()
        test.model.panels.chooseFile = { _ in test.model.lock(.idle); return url }
        await test.model.restore.start()
        #expect(test.model.restore.step == nil)
    }

    /// With the real panels, which would otherwise stay open over the lock screen.
    @Test(arguments: [true, false])
    func lockingClosesAnOpenFilePanel(isRestoring: Bool) async throws {
        let test = try TestApp()
        let panels = test.model.panels
        let asking = Task { isRestoring ? await panels.chooseFile(test.backupFolder) : await panels.chooseDestination("x") }
        #expect(try await eventually { panels.panel?.isVisible == true })
        let panel = try #require(panels.panel)
        test.model.lock(.idle)
        #expect(await asking.value == nil)
        #expect(!panel.isVisible)
        #expect(panels.panel == nil)
    }

    @Test func aDamagedDatabaseIsReplacedFromTheLockScreen() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        test.model.lock(.menu)
        try ruin(test.databaseURL)
        await #expect(throws: VaultError.databaseDamaged) { try await test.model.unlock() }
        let backup = try #require(test.model.vault.backups.list().first).url
        var startedIn: URL?
        test.model.panels.chooseFile = { startedIn = $0; return backup }
        await test.model.restore.start()
        #expect(startedIn?.lastPathComponent == "Backups")
        #expect(question(test.model.restore)?.currentCount == nil)
        test.model.restore.confirm()
        #expect(try test.names() == ["Sample One"])
        test.model.lock(.menu)
    }

    @Test func aMissingDatabaseIsReplacedFromTheWelcomeScreen() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        test.relaunch()
        try FileManager.default.removeItem(at: test.databaseURL)
        test.relaunch()
        guard case .onboarding = test.model.vault.state else { Issue.record("Not onboarding"); return }
        let backup = try #require(test.model.vault.backups.list().first).url
        test.model.panels.chooseFile = { _ in backup }
        await test.model.restore.start()
        test.model.restore.confirm()
        #expect(try test.names() == ["Sample One"])
        test.model.lock(.menu)
    }

    @Test func anotherKeyIsAskedForUntilItFits() async throws {
        let other = try TestApp()
        try other.add("From Another Mac")
        let url = try await other.export()
        other.model.lock(.menu)

        let test = try TestApp()
        test.model.panels.chooseFile = { _ in url }
        let restore = test.model.restore
        await restore.start()
        #expect(restore.step == .needsKey)
        #expect(restore.message == nil)
        await restore.submit(recoveryKey: "not a key")
        #expect(restore.step == .needsKey)
        #expect(restore.message?.contains("typo") == true)
        await restore.submit(recoveryKey: test.recoveryKey)
        #expect(restore.step == .needsKey)
        #expect(restore.message?.contains("doesn’t open this file") == true)
        await restore.submit(recoveryKey: other.recoveryKey)
        #expect(question(restore)?.details == [
            "It has 1 record.",
            "It replaces the 0 records in Roster now. Roster moves a copy of those, and your older backups, to its Set Aside folder, next to Backups.",
            "From then on, Roster’s recovery key is the one you just typed.",
            "Keep your old recovery key too. Only that one opens what’s set aside.",
        ])
        restore.confirm()
        #expect(try test.names() == ["From Another Mac"])
        test.model.lock(.menu)
        try await test.model.unlock()
        #expect(try test.names() == ["From Another Mac"])
        test.model.lock(.menu)
    }

    /// The same words about the keys have to be there when Roster is locked.
    @Test func anotherKeyIsExplainedOnTheLockScreenToo() async throws {
        let other = try TestApp()
        try other.add("From Another Mac")
        let url = try await other.export()
        other.model.lock(.menu)
        let test = try TestApp()
        try test.add("Sample One")
        test.model.lock(.menu)
        test.model.panels.chooseFile = { _ in url }
        await test.model.restore.start(recoveryKey: other.recoveryKey)
        #expect(question(test.model.restore)?.details == [
            "It has 1 record.",
            "Roster moves its old data file, if there is one, and your older backups to its Set Aside folder, next to Backups.",
            "From then on, Roster’s recovery key is the one you just typed.",
            "Keep your old recovery key too. Only that one opens what’s set aside.",
        ])
        test.model.restore.cancel()
    }

    /// Touch ID can stop working. That says nothing about the file, and the recovery key still does.
    @Test func whenTouchIDFailsItAsksForTheRecoveryKey() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        try await test.export()
        test.model.lock(.menu)
        test.keyStore.error = .failed(-25293)
        await test.model.restore.start()
        #expect(test.model.restore.step == .needsKey)
        await test.model.restore.submit(recoveryKey: test.recoveryKey)
        #expect(question(test.model.restore)?.backupCount == 1)
        test.model.restore.cancel()
        let problem = LockScreenView.problem(for: KeyStoreError.failed(-25293))
        #expect(problem.message?.contains("recovery key") == true)
        #expect(!problem.offersRestore)
        #expect(LockScreenView.problem(for: KeyStoreError.canceled).message == nil)
        #expect(LockScreenView.problem(for: VaultError.databaseDamaged).offersRestore)
    }

    /// The question is in the main window, where another sheet would hide it.
    @Test func onlyOneQuestionAtATime() async throws {
        let test = try TestApp()
        try await test.export()
        #expect(test.model.canAskInMainWindow)
        test.model.records?.sheet = .newRecord
        #expect(!test.model.canAskInMainWindow)
        test.model.records?.sheet = nil
        await test.model.restore.start()
        #expect(!test.model.canAskInMainWindow)
        test.model.lock(.menu)
        #expect(!test.model.canAskInMainWindow)
    }

    @Test func saysWhatIsWrongWithAFile() async throws {
        let test = try TestApp()
        let url = try await test.export()
        try Data().write(to: url)
        await test.model.restore.start()
        #expect(test.model.restore.step == .failed("That file isn’t a Roster backup. Choose one that ends in .rosterbackup."))
        test.model.restore.cancel()
        test.model.panels.chooseFile = { _ in test.folder.appending(path: "gone") }
        await test.model.restore.start()
        guard case .failed(let text) = test.model.restore.step else { Issue.record("No message"); return }
        #expect(text.contains("couldn’t read that file"))
        test.model.lock(.menu)
    }

    /// With the folder read-only there can't be a safety copy, so the records have to stay.
    @Test func aFailedRestoreKeepsTheRecordsOpen() async throws {
        let test = try TestApp()
        try test.add("Sample One")
        try await test.export()
        try test.add("Sample Two")
        try FileManager.default.createDirectory(at: test.backupFolder, withIntermediateDirectories: true)
        let path = test.backupFolder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }
        await test.model.restore.start()
        test.model.restore.confirm()
        guard case .failed(let text) = test.model.restore.step else { Issue.record("No message"); return }
        #expect(text.contains("couldn’t save a copy"))
        #expect(try test.names() == ["Sample One", "Sample Two"])
    }
}
