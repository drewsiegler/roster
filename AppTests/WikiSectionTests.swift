import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Linking a record to notes in Drew's wiki, opening them, and finding ones that were renamed.
@MainActor
struct WikiSectionTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let wiki: WikiVault
    private let folder: URL
    private let jordan: Record
    private let opened = Opened()
    /// The model doesn't keep it alive.
    private let undo = UndoManager()

    @MainActor private final class Opened {
        var urls: [String] = []
        var works = true
    }

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
        undo.groupsByEvent = false
        records.undoManager = undo
        folder = vault.folder.appending(path: "Sample Wiki", directoryHint: .isDirectory)
        for name in ["People", ".obsidian"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        for path in ["Zoning.md", "People/Jordan Example.md", "People/Sam Sample.md"] {
            try Data("Sample text.".utf8).write(to: folder.appending(path: path))
        }
        wiki = WikiVault(settings: AppSettings(defaults: try #require(UserDefaults(suiteName: "RosterTests-\(UUID().uuidString)"))))
        try wiki.choose(folder)
        let opened = opened
        records.wiki = wiki
        records.openURL = { opened.urls.append($0.absoluteString); return opened.works }
        jordan = try records.records.create(.person, name: "Jordan Example")
        records.selection = [jordan.id]
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            DetailView(records: records).frame(width: 380, height: 900)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private var linking: NoteLinking? { if case .linkNote(let linking) = records.sheet { linking } else { nil } }
    private var titles: [String] { records.linkedNotes.map(\.note.title) }

    private func rename(_ path: String, to other: String) throws {
        try FileManager.default.moveItem(at: folder.appending(path: path), to: folder.appending(path: other))
    }

    /// Opens the sheet and waits for the vault to be read.
    private func ask(insteadOf old: LinkedNote? = nil) async throws -> NoteLinking {
        records.askToLinkNote(insteadOf: old)
        let linking = try #require(linking)
        #expect(try await eventually { linking.step != .reading })
        return linking
    }

    private func link(_ path: String) throws -> LinkedNote {
        records.link(WikiNote(path), to: jordan.id)
        return try #require(records.linkedNotes.first { $0.note.relativePath == path })
    }

    // MARK: Linking

    @Test func typingFindsANoteAndLinkingItCanBeUndone() async throws {
        let linking = try await ask()
        #expect(linking.step == .ready && linking.matches.map(\.title) == ["Jordan Example", "Sam Sample", "Zoning"])
        linking.text = "zon"
        #expect(linking.choice?.title == "Zoning")
        records.finish(linking)
        #expect(records.sheet == nil && titles == ["Zoning"])
        #expect(undo.undoActionName == "Link Note")
        undo.undo()
        #expect(titles.isEmpty)
        undo.redo()
        #expect(titles == ["Zoning"])
    }

    @Test func notesAlreadyLinkedArentOffered() async throws {
        _ = try link("Zoning.md")
        #expect(try await ask().matches.map(\.title) == ["Jordan Example", "Sam Sample"])
    }

    @Test func theSheetAsksForAVaultIfThereIsNone() async throws {
        wiki.stopUsing()
        let linking = try await ask()
        #expect(linking.step == .noVault)
        let folder = folder
        records.chooseWiki = { folder }
        await records.chooseVault(for: linking)
        #expect(try await eventually { linking.step == .ready })
        #expect(linking.matches.count == 3)
    }

    /// Obsidian makes a hidden folder in every vault it opens.
    @Test func aFolderThatIsntAVaultAsksFirst() async throws {
        wiki.stopUsing()
        let linking = try await ask(), people = folder.appending(path: "People", directoryHint: .isDirectory), folder = folder
        records.chooseWiki = { people }
        let window = TestWindow(Host(records: records))
        await records.chooseVault(for: linking)
        #expect(linking.step == .notAVault && linking.doubtful == people && !wiki.isChosen)
        #expect(try await eventually { window.shows("isn’t an Obsidian vault") && window.shows("Use It Anyway") })
        // Choosing the right one asks nothing.
        records.chooseWiki = { folder }
        await records.chooseVault(for: linking)
        #expect(try await eventually { linking.step == .ready })
        #expect(wiki.name == "Sample Wiki")
        window.close()
    }

    @Test func drewCanUseItAnyway() async throws {
        wiki.stopUsing()
        let linking = try await ask(), people = folder.appending(path: "People", directoryHint: .isDirectory)
        records.chooseWiki = { people }
        await records.chooseVault(for: linking)
        records.useAnyway(for: linking)
        #expect(try await eventually { linking.step == .ready })
        #expect(wiki.name == "People" && linking.matches.map(\.title) == ["Jordan Example", "Sam Sample"])
        // Closing the sheet lets go of the folder, once it's out of sight.
        linking.ask(about: people)
        records.sheet = nil
        #expect(try await eventually { linking.doubtful == nil })
        // It isn't asked about again.
        #expect(try await ask().step == .ready)
    }

    @Test func aVaultThatCantBeFoundSaysSo() async throws {
        try FileManager.default.removeItem(at: folder)
        #expect(try await ask().step == .unavailable)
    }

    // MARK: Opening

    @Test func openingANoteHandsObsidianItsAddress() async throws {
        let note = try link("People/Jordan Example.md")
        await records.open(note)
        #expect(opened.urls == ["obsidian://open?vault=Sample%20Wiki&file=People%2FJordan%20Example.md"])
        #expect(records.problem == nil)
    }

    @Test func obsidianNotBeingInstalledSaysSo() async throws {
        opened.works = false
        await records.open(try link("Zoning.md"))
        #expect(records.problem?.contains("Obsidian") == true)
        #expect(records.problem?.contains("Zoning") == false)
    }

    /// Obsidian would open nothing, or a note with a shorter name.
    @Test func aNoteObsidianCantOpenSaysWhy() async throws {
        try rename("Zoning.md", to: "Zoning #5.md")
        let note = try link("Zoning #5.md")
        await records.open(note)
        #expect(opened.urls.isEmpty)
        #expect(records.problem?.contains("#") == true && records.problem?.contains("Zoning") == false)
        // It's there, so it isn't called missing.
        #expect(try await eventually { records.missingNotes == [] })
        // Once it's gone or renamed, that's what matters.
        try rename("Zoning #5.md", to: "Zoning 5.md")
        records.problem = nil
        await records.open(note)
        #expect(records.problem == nil && records.missingNotes == [note.note])
    }

    /// Obsidian would only say it can't find it.
    @Test func aRenamedNoteIsMarkedAndNotOpened() async throws {
        let note = try link("Zoning.md")
        #expect(try await eventually { records.missingNotes == [] })
        try rename("Zoning.md", to: "Zoning Rules.md")
        await records.open(note)
        #expect(opened.urls.isEmpty && records.missingNotes == [note.note])
    }

    /// Drew renames a note in Obsidian and comes back.
    @Test func comingBackToRosterChecksTheNotesAgain() async throws {
        let note = try link("Zoning.md")
        #expect(try await eventually { records.missingNotes == [] })
        try rename("Zoning.md", to: "Zoning Rules.md")
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        #expect(try await eventually { records.missingNotes == [note.note] })
    }

    @Test func withoutTheVaultNothingIsCalledMissing() async throws {
        let note = try link("Zoning.md")
        #expect(try await eventually { records.missingNotes == [] })
        wiki.stopUsing()
        #expect(try await eventually { records.missingNotes == nil })
        await records.open(note)
        #expect(opened.urls.isEmpty && records.problem?.contains("Settings") == true)
    }

    // MARK: Fixing and removing

    @Test func relinkingFixesARenamedNote() async throws {
        let note = try link("Zoning.md")
        try rename("Zoning.md", to: "Zoning Rules.md")
        let linking = try await ask(insteadOf: note)
        #expect(linking.text == "Zoning" && linking.choice?.title == "Zoning Rules")
        records.finish(linking)
        #expect(titles == ["Zoning Rules"] && records.linkedNotes.first?.id == note.id)
        #expect(undo.undoActionName == "Relink Note")
        #expect(try await eventually { records.missingNotes == [] })
        undo.undo()
        #expect(titles == ["Zoning"])
    }

    /// Nothing in the vault is like the old name, so the list starts with every note.
    @Test func relinkingToADifferentNameOffersEveryNote() async throws {
        let note = try link("Zoning.md")
        try rename("Zoning.md", to: "Land Use.md")
        let linking = try await ask(insteadOf: note)
        #expect(linking.text.isEmpty && linking.matches.map(\.title) == ["Jordan Example", "Land Use", "Sam Sample"])
    }

    /// Without the mouse: Records → Edit Linked Notes…, then ⌘R.
    @Test func theListOfNotesRelinksAndRemovesFromTheKeyboard() async throws {
        _ = try link("Sam Sample.md")
        _ = try link("Zoning.md")
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        records.askToEditNotes()
        #expect(try await eventually { window.shows("Edit Linked Notes") })
        try await Task.sleep(for: .milliseconds(150))
        try window.press(.delete)
        #expect(try await eventually { titles == ["Zoning"] })
        try window.press(.commandR)
        #expect(try await eventually { linking?.old?.note.title == "Zoning" })
    }

    @Test func removingANoteLeavesTheFileAlone() throws {
        let note = try link("Zoning.md")
        records.remove(note)
        #expect(titles.isEmpty && undo.undoActionName == "Remove Note")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Zoning.md").path))
        undo.undo()
        #expect(titles == ["Zoning"])
    }

    // MARK: Locking

    @Test func lockingDropsEveryName() async throws {
        _ = try link("Zoning.md")
        let linking = try await ask()
        linking.text = "sam"
        records.close()
        #expect(records.sheet == nil && records.linkedNotes.isEmpty && records.missingNotes == nil)
        #expect(linking.text.isEmpty && linking.matches.isEmpty && linking.choice == nil && !linking.holdsNames)
    }

    @Test func lockingDropsTheNameOfARenamedNote() async throws {
        let linking = try await ask(insteadOf: try link("Zoning.md"))
        records.close()
        #expect(linking.old == nil && !linking.holdsNames)
    }

    @Test func lockingWhileTheVaultIsReadKeepsNothing() async throws {
        records.askToLinkNote()
        let linking = try #require(linking)
        records.close()
        await linking.work?.value
        #expect(!linking.holdsNames && linking.matches.isEmpty)
    }

    /// The names can arrive just after the sheet lets go of everything.
    @Test func namesThatArriveAfterLockingArentKept() async throws {
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        let linking = NoteLinking(recordID: jordan.id, linked: [])
        linking.read {
            // Cancelling ends this early, and the names come back all the same.
            for await _ in arrivals { break }
            return [WikiNote("Zoning.md")]
        }
        linking.forget()
        arrival.yield()
        await linking.work?.value
        #expect(!linking.holdsNames && linking.matches.isEmpty && linking.step == .reading)
    }

    // MARK: On screen

    @Test func theDetailColumnShowsNotesAndMarksBrokenOnes() async throws {
        _ = try link("People/Jordan Example.md")
        _ = try link("Zoning.md")
        try rename("Zoning.md", to: "Zoning Rules.md")
        records.checkNotes()
        #expect(try await eventually { records.missingNotes?.count == 1 })
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        #expect(try await eventually { window.shows("Jordan Example") && window.shows("Can’t find this note") })
        try window.click("Relink…")
        #expect(try await eventually { linking?.old?.note.title == "Zoning" })
    }

    @Test func returnLinksTheNoteThatsHighlighted() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        records.askToLinkNote()
        #expect(try await eventually { linking?.step == .ready })
        try await Task.sleep(for: .milliseconds(150))
        try window.type("sam")
        #expect(try await eventually { linking?.choice?.title == "Sam Sample" })
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter, isForText: true)
        #expect(try await eventually { titles == ["Sam Sample"] })
    }
}
