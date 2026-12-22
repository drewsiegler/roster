import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Logging an email that was saved as a file: dropped on the window, or chosen with File → Log an Email…
@MainActor
struct EmailLogTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private static let zoning = """
        From: Jordan Example <Jordan@example.org>
        To: Test Sam <sam@example.org>, new@example.org
        Cc: Casey Park <casey@example.org>
        Subject: Zoning meeting
        Date: Wed, 16 Dec 2026 09:14:03 -0800

        SECRET MESSAGE
        """

    private func file(_ text: String, _ name: String = "email.eml") throws -> URL {
        let url = vault.folder.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @discardableResult
    private func add(_ name: String, _ email: String? = nil) throws -> String {
        let id = try vault.records.create(.person, name: name).id
        if let email { try vault.records.setText(email, of: .email, for: [id]) }
        return id
    }

    private var logging: Logging? { if case .log(let logging) = records.sheet { logging } else { nil } }

    private func drop(_ text: String) async throws -> Logging {
        await records.open([try file(text)])
        return try #require(logging, "\(records.problem ?? "nothing opened")")
    }

    private func people() throws -> [String: String?] {
        Dictionary(uniqueKeysWithValues: try vault.records.rows(RecordQuery()).map { ($0.name, $0.email) })
    }

    private func undoManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        records.undoManager = manager
        return manager
    }

    private func undoing(_ manager: UndoManager, _ work: () -> Void) {
        manager.beginUndoGrouping()
        work()
        manager.endUndoGrouping()
    }

    // MARK: Filling it in

    @Test func anEmailFillsInTheEntry() async throws {
        let jordan = try add("Jordan Example", "jordan@example.org"), sam = try add("Test Sam", "sam@example.org")
        let logging = try await drop(Self.zoning)
        #expect(logging.type == .email && logging.summary == "Zoning meeting" && logging.body.isEmpty)
        #expect(logging.chips.map(\.id) == [.record(jordan), .record(sam)])
        #expect(try vault.interactions.interactions(of: jordan).isEmpty, "Nothing is saved until Drew says so.")

        #expect(records.save(logging))
        let entry = try #require(try vault.interactions.interactions(of: jordan).first)
        // To the second, though the sheet shows minutes.
        #expect(entry.details.occurredAt == "2026-12-16T17:14:03.000Z" && entry.details.type == .email)
        #expect(!"\(entry)".contains("SECRET"))
        #expect(try people().count == 2)
    }

    @Test func whoeverIsntInRosterIsOnlyAddedByDrew() async throws {
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop(Self.zoning)
        #expect(logging.strangers.map(\.address) == ["sam@example.org", "new@example.org", "casey@example.org"])
        #expect(logging.chips.count == 1)
        logging.add(logging.strangers[2])
        #expect(logging.strangers.map(\.address) == ["sam@example.org", "new@example.org"])
        #expect(logging.chips.last?.name == "Casey Park")
        // Changing their mind puts it back on the list.
        logging.remove(try #require(logging.chips.last).id)
        #expect(logging.strangers.count == 3)
        #expect(records.save(logging))
        #expect(try people().keys.sorted() == ["Jordan Example"])
    }

    @Test func aNewPersonKeepsTheAddress() async throws {
        let manager = undoManager()
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop(Self.zoning)
        logging.search.text = "half a na"
        for stranger in logging.strangers { logging.add(stranger) }
        #expect(logging.strangers.isEmpty && logging.search.text == "half a na")
        logging.search.text = ""
        undoing(manager) { #expect(records.save(logging)) }
        // Someone with only an address goes by it.
        #expect(try people() == ["Jordan Example": "jordan@example.org", "Test Sam": "sam@example.org", "Casey Park": "casey@example.org", "new@example.org": "new@example.org"])
        manager.undo()
        #expect(try people().keys.sorted() == ["Jordan Example"])
        manager.redo()
        #expect(try people().count == 4)
    }

    @Test func aSharedAddressAsksWho() async throws {
        let riley = try add("Test Riley", "home@example.org"), sam = try add("Test Sam", "HOME@example.org")
        let logging = try await drop("From: Home <home@example.org>\nSubject: Hi\n\n")
        #expect(logging.chips.isEmpty && logging.strangers.isEmpty)
        #expect(logging.sharing.map(\.address) == ["home@example.org"])
        #expect(logging.sharing.first?.chips.map(\.id) == [.record(riley), .record(sam)])
        // With nobody chosen there's no one to log it for.
        #expect(!records.save(logging))
        logging.add(try #require(logging.sharing.first?.chips.last))
        #expect(logging.chips.map(\.name) == ["Test Sam"])
        // It could have been to both.
        #expect(logging.sharing.first?.chips.map(\.name) == ["Test Riley"])
        #expect(records.save(logging))
        #expect(try vault.interactions.interactions(of: sam).count == 1 && vault.interactions.interactions(of: riley).isEmpty)
    }

    /// "Not in Roster" would be wrong, and adding them would make a second record.
    @Test func someoneInTheArchiveIsAChoice() async throws {
        let casey = try add("Casey Park", "casey@example.org")
        _ = try vault.records.archive([casey])
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        let logging = try await drop("From: Casey Park <casey@example.org>\nSubject: Hi\n\n")
        #expect(logging.strangers.isEmpty && logging.sharing.first?.chips.map(\.id) == [.record(casey)])
        #expect(try await eventually { window.texts.contains { $0.contains("casey@example.org") && $0.contains("Archive") } }, "\(window.texts)")
        #expect(!window.texts.contains { $0.contains("Not in Roster") })
        logging.add(try #require(logging.sharing.first?.chips.first))
        #expect(records.save(logging))
        #expect(try vault.interactions.interactions(of: casey).count == 1)
        #expect(try vault.records.rows(RecordQuery(scope: .includingArchived)).count == 1)
    }

    /// Two people can share an address when only one of them is in Roster.
    @Test func anotherNameAtSomeonesAddressIsShown() async throws {
        try add("Test Riley", "home@example.org")
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        let logging = try await drop("From: Casey Park <home@example.org>\nSubject: Hi\n\n")
        #expect(logging.chips.map(\.name) == ["Test Riley"] && logging.otherNames.map(\.name) == ["Casey Park"])
        #expect(try await eventually { window.shows("Casey Park") }, "\(window.texts)")
        #expect(!window.texts.contains { $0.contains("Not in Roster") })
        logging.add(try #require(logging.otherNames.first))
        #expect(logging.otherNames.isEmpty)
        #expect(records.save(logging))
        #expect(try people() == ["Test Riley": "home@example.org", "Casey Park": "home@example.org"])
    }

    @Test func aLastNameThatsFirstIsAddedLast() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        let logging = try await drop("From: \"Diaz, Test Morgan\" <morgan@example.org>\nSubject: Hi\n\n")
        #expect(try await eventually { window.shows("Test Morgan Diaz") }, "\(window.texts)")
        logging.add(try #require(logging.strangers.first))
        #expect(logging.strangers.isEmpty && logging.chips.map(\.name) == ["Test Morgan Diaz"])
        #expect(records.save(logging))
        #expect(try people() == ["Test Morgan Diaz": "morgan@example.org"])
    }

    @Test func nothingIsMerged() async throws {
        try add("Casey Park")
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop(Self.zoning)
        logging.add(try #require(logging.strangers.last))
        #expect(records.save(logging))
        #expect(try vault.records.rows(RecordQuery()).filter { $0.name == "Casey Park" }.map(\.email).compactMap(\.self) == ["casey@example.org"])
        #expect(try vault.records.rows(RecordQuery()).count == 3)
    }

    @Test func aMissingDateStartsAtNowAndSaysSo() async throws {
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop("From: jordan@example.org\nSubject: Hi\n\n")
        let when = try #require(TypedDate.date(logging.when, isDay: false))
        #expect(abs(when.timeIntervalSinceNow) < 120)
        #expect(logging.isMissingDate)
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.texts.contains { $0.contains("can’t tell when it was sent") } }, "\(window.texts)")
    }

    // MARK: The sheet

    @Test func theSheetSaysWhatItReadAndWhoIsntThere() async throws {
        try add("Jordan Example", "jordan@example.org")
        try add("Test Riley", "casey@example.org")
        try add("Test Morgan", "casey@example.org")
        let window = TestWindow(Host(records: records))
        await records.open([try file(Self.zoning)])
        #expect(try await eventually { window.shows("Log Interaction") && window.shows("sam@example.org") }, "\(window.texts)")
        #expect(window.texts.contains { $0.contains("never reads the message") } && window.shows("new@example.org") && window.shows("Test Sam"))
        #expect(window.texts.contains { $0.contains("casey@example.org") })
        #expect(!window.texts.contains { $0.contains("SECRET") })
    }

    @Test func addingWorksWithTheMouseAndTheKeyboard() async throws {
        try add("Jordan Example", "jordan@example.org")
        let window = TestWindow(Host(records: records))
        let logging = try await drop(Self.zoning)
        #expect(try await eventually { window.isEnabled("Add Test Sam") && window.focus == "Summary" }, "\(window.texts)")
        try window.click("Add Test Sam")
        #expect(try await eventually { logging.chips.map(\.name) == ["Jordan Example", "Test Sam"] && !window.isEnabled("Add Test Sam") })
        // Summary, type, when, with, and then the first Add.
        for _ in 0..<4 {
            try window.press(.tab)
            try await Task.sleep(for: .milliseconds(50))
        }
        try window.press(.space)
        #expect(try await eventually { logging.chips.last?.name == "new@example.org" }, "\(window.focus ?? "nil") \(logging.chips.map(\.name))")
        #expect(logging.search.text.isEmpty && logging.body.isEmpty && logging.summary == "Zoning meeting")
    }

    /// Nothing was written yet, and the file is still there.
    @Test func closingItRightAwayDoesntAsk() async throws {
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop(Self.zoning)
        #expect(!logging.hasWriting && logging.isWorthKeeping)
        logging.add(logging.strangers[0])
        #expect(logging.hasWriting)
    }

    @Test func closingItLetsGoOfEveryName() async throws {
        try add("Jordan Example", "jordan@example.org")
        try add("Test Riley", "casey@example.org")
        try add("Test Morgan", "casey@example.org")
        let logging = try await drop(Self.zoning)
        #expect(!logging.strangers.isEmpty && !logging.sharing.isEmpty)
        logging.forget()
        #expect(logging.strangers.isEmpty && logging.sharing.isEmpty && logging.chips.isEmpty && logging.draft.email == nil)
    }

    // MARK: When Roster locks

    @Test func lockingKeepsItAsADraft() async throws {
        try add("Jordan Example", "jordan@example.org")
        try add("Test Riley", "casey@example.org")
        try add("Test Morgan", "casey@example.org")
        let first = try await drop(Self.zoning)
        first.add(first.strangers[1])
        let (when, names) = (first.when, first.chips.map(\.name))
        records.close()

        let reopened = RecordsModel(database: try vault.reopenedDatabase())
        defer { reopened.close() }
        guard case .log(let logging) = reopened.sheet else { throw CancellationError() }
        #expect(logging.wasInterrupted && logging.type == .email && logging.summary == "Zoning meeting" && logging.when == when)
        #expect(logging.chips.map(\.name) == names && logging.strangers.map(\.address) == ["sam@example.org"])
        #expect(logging.sharing.first?.chips.map(\.name) == ["Test Morgan", "Test Riley"])
        #expect(reopened.save(logging))
        #expect(try RecordRepository(vault.reopenedDatabase()).rows(RecordQuery()).contains { $0.email == "new@example.org" })
    }

    /// Roster can lock after an entry is saved and before its sheet has closed. A draft of it would be logged twice.
    @Test func whatsSavedDoesntComeBackAsADraft() async throws {
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop(Self.zoning)
        #expect(records.save(logging) && records.sheet != nil)
        records.close()
        #expect(try DraftRepository(vault.reopenedDatabase()).load() == nil)
    }

    /// One that came back after a lock is still kept until its sheet closes.
    @Test func whatCameBackAndIsSavedDoesntComeBackAgain() async throws {
        try add("Jordan Example", "jordan@example.org")
        _ = try await drop(Self.zoning)
        records.close()
        let database = try vault.reopenedDatabase(), later = RecordsModel(database: database)
        guard case .log(let logging) = later.sheet else { throw CancellationError() }
        #expect(later.save(logging) && later.sheet != nil)
        later.close()
        #expect(try DraftRepository(database).load() == nil)
    }

    @Test func lockingWhileTheFileIsReadOpensNothing() async throws {
        let url = try file(Self.zoning)
        let opening = Task { await records.open([url]) }
        // Lets it get as far as reading the file, which isn't on the main thread.
        await Task.yield()
        records.close()
        await opening.value
        #expect(records.sheet == nil && records.problem == nil)
    }

    // MARK: What isn't logged

    @Test func anUnfinishedEntryIsntReplaced() async throws {
        try add("Jordan Example", "jordan@example.org")
        let logging = try await drop(Self.zoning)
        logging.summary = "What I was writing"
        let (email, spreadsheet) = (try file("", "another.eml"), try file("", "people.csv"))
        #expect(records.isLogging(anotherEmailIn: [email]) && !records.isLogging(anotherEmailIn: [spreadsheet]))
        await records.open([try file("From: other@example.org\nSubject: Another\n\n", "other.eml")])
        #expect(self.logging == logging && logging.summary == "What I was writing")
        #expect(logging.complaint == "Finish this entry first, then drop the email again.")
    }

    @Test func twoEmailsAtOnceAreRefused() async throws {
        await records.open([try file(Self.zoning, "one.eml"), try file(Self.zoning, "two.EML")])
        #expect(records.sheet == nil && records.problem == "Roster logs one email at a time. Drop them one by one.")
        records.problem = nil
        await records.open([try file(Self.zoning, "one.eml"), try file("Name\nJordan", "people.csv")])
        #expect(records.sheet == nil && records.problem == "Roster logs one email at a time. Drop them one by one.")
    }

    @Test func aFileThatIsntAnEmailSaysWhatToDo() async throws {
        await records.open([try file("Name,Email\nJordan,jordan@example.org")])
        #expect(records.sheet == nil && records.problem?.contains("isn’t an email Roster can read") == true)
        records.problem = nil
        await records.open([vault.folder.appending(path: "gone.eml")])
        #expect(records.problem?.contains("couldn’t open that file") == true)
        records.problem = nil
        for name in ["one.msg", "one.emlx", "one.mbox"] {
            await records.open([try file(Self.zoning, name)])
            #expect(records.sheet == nil && records.problem?.contains("ends in .eml") == true, "\(name)")
            records.problem = nil
        }
    }

    /// What some email apps give when a message is dragged straight out of them.
    @Test func aMessageDraggedOutOfAnEmailAppSaysToSaveItFirst() async throws {
        await records.open([try #require(URL(string: "message:%3Cone@example.org%3E"))])
        #expect(records.sheet == nil && records.problem?.contains("Save the email as a file") == true)
    }

    @Test func otherFilesAreStillImported() async throws {
        await records.open([try file("Name,Email\nJordan,jordan@example.org\n", "people.csv")])
        guard case .importing = records.sheet else { throw CancellationError() }
    }

    // MARK: File → Log an Email…

    @Test func theMenuAsksForAFile() async throws {
        let app = try TestApp()
        let url = app.folder.appending(path: "email.eml")
        try Data(Self.zoning.utf8).write(to: url)
        app.model.panels.chooseEmail = { url }
        await app.model.logEmailByAsking()
        guard case .log(let logging) = app.model.records?.sheet else { throw CancellationError() }
        #expect(logging.summary == "Zoning meeting")
        // Another can't be asked for while this one is open.
        var asked = false
        app.model.panels.chooseEmail = { asked = true; return url }
        await app.model.logEmailByAsking()
        #expect(!asked)
    }
}
