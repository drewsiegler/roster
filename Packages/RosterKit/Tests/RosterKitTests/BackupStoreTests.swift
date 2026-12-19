import Foundation
import Testing
@testable import RosterKit

struct BackupStoreTests {
    private let directory: TemporaryDirectory
    private let store: BackupStore

    init() throws {
        directory = try TemporaryDirectory()
        store = BackupStore(folder: directory.url)
    }

    private func add(_ names: String...) throws {
        for name in names { try Data(name.utf8).write(to: directory.url.appending(path: name)) }
    }

    private func names() throws -> [String] { try directory.files().keys.sorted() }

    @Test func namesOneFileForEachDay() throws {
        let noon = try #require(Timestamp.date(fromDay: "2026-12-19"))
        #expect(store.dailyURL(for: noon).lastPathComponent == "roster-2026-12-19.rosterbackup")
        #expect(store.dailyURL(for: noon + 3600) == store.dailyURL(for: noon))
        #expect(store.dailyURL(for: noon + 86_400).lastPathComponent == "roster-2026-12-20.rosterbackup")
    }

    @Test func listsTheNewestFirstAndOnlyBackups() throws {
        try add("roster-2026-12-18.rosterbackup", "roster-2026-12-19.rosterbackup", "before-restore-2026-12-19-101500.rosterbackup",
                ".roster-2026-12-19.rosterbackup.unfinished", "notes.txt", "roster-someday.rosterbackup")
        let backups = store.list()
        #expect(backups.map(\.url.lastPathComponent) == [
            "roster-2026-12-19.rosterbackup", "roster-2026-12-18.rosterbackup", "before-restore-2026-12-19-101500.rosterbackup",
        ])
        #expect(backups.map(\.isBeforeRestore) == [false, false, true])
        #expect(backups[0].size == 30)
        #expect(abs(backups[0].date.timeIntervalSinceNow) < 60)
    }

    @Test func aFolderThatIsNotThereHasNoBackups() {
        #expect(BackupStore(folder: directory.url.appending(path: "nothing")).list() == [])
    }

    /// By the day in the name. A file's own date changes when it's copied.
    @Test func pruningKeepsTheNewest() throws {
        try add("roster-2026-12-01.rosterbackup", "roster-2026-12-19.rosterbackup", "roster-2026-12-18.rosterbackup", "roster-2025-12-31.rosterbackup")
        store.prune(keeping: 2)
        #expect(try names() == ["roster-2026-12-18.rosterbackup", "roster-2026-12-19.rosterbackup"])
    }

    /// Nothing is deleted because of its age, so a month away from Roster costs no backups.
    @Test func oldBackupsStayUntilThereAreEnoughNewerOnes() throws {
        try add("roster-2020-01-01.rosterbackup", "roster-2020-01-02.rosterbackup")
        store.prune(keeping: 2)
        #expect(try names().count == 2)
    }

    @Test func pruningLeavesOtherFilesAloneAndKeepsThreeCopiesFromRestores() throws {
        try add("notes.txt", "roster-2026-12-19.rosterbackup")
        for hour in 10...14 { try add("before-restore-2026-12-19-\(hour)0000.rosterbackup") }
        store.prune(keeping: 1)
        #expect(try names() == [
            "before-restore-2026-12-19-120000.rosterbackup", "before-restore-2026-12-19-130000.rosterbackup",
            "before-restore-2026-12-19-140000.rosterbackup", "notes.txt", "roster-2026-12-19.rosterbackup",
        ])
    }

    @Test func neverPrunesEverything() throws {
        try add("roster-2026-12-19.rosterbackup")
        store.prune(keeping: 0)
        #expect(try names().count == 1)
    }

    @Test func twoCopiesInTheSameSecondGetTheirOwnNames() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = store.beforeRestoreURL(at: now)
        #expect(first.lastPathComponent.wholeMatch(of: /before-restore-\d{4}-\d{2}-\d{2}-\d{6}\.rosterbackup/) != nil)
        try add(first.lastPathComponent)
        let second = store.beforeRestoreURL(at: now)
        #expect(second != first)
        try add(second.lastPathComponent)
        #expect(store.list().count == 2)
    }
}
