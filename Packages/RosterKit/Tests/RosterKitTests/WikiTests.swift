import Foundation
import Testing
@testable import RosterKit

/// Links from records to notes in Drew's wiki. Roster reads the notes' names and nothing else.
@Suite struct WikiTests {
    private let test: TestDatabase
    private let jordan: Record

    init() throws {
        test = try TestDatabase()
        jordan = try test.records.create(.person, name: "Jordan Example")
    }

    private func links() throws -> [String] { try test.wiki.links(of: jordan.id).map(\.note.relativePath) }

    // MARK: Notes

    @Test func aNoteHasATitleAndAFolder() {
        #expect(WikiNote("People/Board/Jordan Example.md").title == "Jordan Example")
        #expect(WikiNote("People/Board/Jordan Example.md").folder == "People/Board")
        #expect(WikiNote("Meeting v1.2.md").title == "Meeting v1.2")
        #expect(WikiNote("Meeting v1.2.md").folder == nil)
    }

    /// A bare & or # would cut the name short, and Obsidian would open the wrong note or make a new one.
    @Test(arguments: [
        ("Jordan Example.md", "Jordan%20Example.md"),
        ("People/Jordan.md", "People%2FJordan.md"),
        ("Rent & Repairs.md", "Rent%20%26%20Repairs.md"),
        ("Why now?.md", "Why%20now%3F.md"),
        ("50% + 1 = win.md", "50%25%20%2B%201%20%3D%20win.md"),
        ("José.md", "Jos%C3%A9.md"),
        ("Jose\u{301}.md", "Jos%C3%A9.md"),
    ])
    func aNotesAddressKeepsItsWholeName(path: String, encoded: String) throws {
        let url = try #require(WikiNote(path).url(inVault: "My Wiki & Notes"))
        #expect(url.absoluteString == "obsidian://open?vault=My%20Wiki%20%26%20Notes&file=\(encoded)")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.map(\.value) == ["My Wiki & Notes", path.precomposedStringWithCanonicalMapping])
    }

    /// Obsidian cuts the name at the #, even an encoded one. It would open nothing, or "Local" instead of "Local #5".
    @Test func aNoteWithANumberSignHasNoAddress() {
        #expect(WikiNote("Local #5.md").url(inVault: "Wiki") == nil)
        #expect(WikiNote("Local #5/Jordan.md").url(inVault: "Wiki") == nil)
        #expect(WikiNote("Jordan.md").url(inVault: "Wiki #5")?.absoluteString == "obsidian://open?vault=Wiki%20%235&file=Jordan.md")
    }

    /// Only its name is looked for. What Obsidian keeps in it is never read.
    @Test func aVaultHasObsidiansFolderInIt() throws {
        let vault = try TestWiki(["Zoning.md", "People/Jordan Example.md"])
        #expect(!WikiFolder.isVault(vault.url))
        try vault.makeFolder(".obsidian")
        #expect(WikiFolder.isVault(vault.url) && !WikiFolder.isVault(vault.url.appending(path: "People")))
        #expect(!WikiFolder.isVault(vault.url.appending(path: "Gone")))
        #expect(try !WikiFolder.isVault(TestWiki([".obsidian"]).url))
    }

    // MARK: Finding them

    @Test func notesAreFoundByNameInEveryFolder() throws {
        let vault = try TestWiki(["Zoning.md", "People/Jordan Example.md", "People/Board/Sam Sample.MD", "José.md",
                                   ".obsidian/plugins/readme.md", ".trash/Old.md", "People/.hidden.md", "photo.png", "notes.md.txt"])
        try vault.makeFolder("Archive.md")
        #expect(Set(try WikiFolder.find(in: vault.url).map(\.relativePath)) == [
            "Zoning.md", "People/Jordan Example.md", "People/Board/Sam Sample.MD", "José.md",
        ])
    }

    /// Notes that can't be opened are still found, so nothing tried to open one.
    @Test func notesAreNeverOpenedOrChanged() throws {
        let vault = try TestWiki(["Zoning.md", "People/Jordan Example.md"])
        try vault.lockNotes()
        let before = try vault.snapshot()
        let notes = try WikiFolder.find(in: vault.url)
        #expect(notes.count == 2)
        #expect(notes.allSatisfy { WikiFolder.has($0, in: vault.url) })
        #expect(try vault.snapshot() == before)
    }

    @Test func aVaultThatIsntThereSaysSo() throws {
        let vault = try TestWiki(["Zoning.md"])
        let gone = vault.url.appending(path: "Unplugged")
        #expect(throws: WikiError.unavailable) { try WikiFolder.find(in: gone) }
        #expect(throws: WikiError.unavailable) { try WikiFolder.find(in: vault.url.appending(path: "Zoning.md")) }
    }

    @Test func aRenamedNoteIsntThereAnymore() throws {
        let vault = try TestWiki(["People/Jordan.md"])
        #expect(WikiFolder.has(WikiNote("People/Jordan.md"), in: vault.url))
        try vault.move("People/Jordan.md", to: "People/Jordan Example.md")
        #expect(!WikiFolder.has(WikiNote("People/Jordan.md"), in: vault.url))
        #expect(WikiFolder.has(WikiNote("People/Jordan Example.md"), in: vault.url))
    }

    @Test func typingFindsNotesByTitleAndThenByFolder() {
        let index = WikiNoteIndex(["Board/Rent.md", "Rent Board.md", "Tenant Rents.md", "José Example.md", "Zoning.md"].map { WikiNote($0) })
        #expect(index.matches("rent").map(\.title) == ["Rent", "Rent Board", "Tenant Rents"])
        #expect(index.matches("board rent").map(\.title) == ["Rent Board", "Rent"])
        #expect(index.matches("jose").map(\.title) == ["José Example"])
        #expect(index.matches("nothing like it").isEmpty)
        #expect(index.matches("  ").map(\.title) == ["José Example", "Rent", "Rent Board", "Tenant Rents", "Zoning"])
        #expect(index.matches("", limit: 2).count == 2)
    }

    // MARK: Linking

    @Test func linkingANoteCanBeUndoneAndRedone() throws {
        let undo = try test.wiki.link(jordan.id, to: WikiNote("People/Jordan.md"), inVault: "Wiki")
        let link = try #require(try test.wiki.links(of: jordan.id).first)
        #expect(link.note.relativePath == "People/Jordan.md" && link.vaultName == "Wiki")
        let redo = try undo.applied(to: test.database)
        #expect(try links().isEmpty)
        _ = try redo.applied(to: test.database)
        #expect(try test.wiki.links(of: jordan.id) == [link])
    }

    @Test func linksAreInOrderOfTheirTitles() throws {
        for path in ["Zoning.md", "People/anna.md", "Budget.md"] { try test.wiki.link(jordan.id, to: WikiNote(path), inVault: "Wiki") }
        #expect(try links() == ["People/anna.md", "Budget.md", "Zoning.md"])
    }

    /// The path is what counts: the vault's folder may have been renamed, and an accent can be written two ways.
    @Test func aNoteIsLinkedOnce() throws {
        try test.wiki.link(jordan.id, to: WikiNote("José.md"), inVault: "Wiki")
        #expect(try test.wiki.link(jordan.id, to: WikiNote("Jose\u{301}.md"), inVault: "Wiki 2").isEmpty)
        #expect(try links() == ["José.md"])
    }

    @Test func aRecordThatsGoneGetsNoLink() throws {
        #expect(try test.wiki.link("gone", to: WikiNote("Zoning.md"), inVault: "Wiki").isEmpty)
        #expect(try test.count("wikiLink") == 0)
    }

    @Test func relinkingPointsAtTheNewNameAndCanBeUndone() throws {
        try test.wiki.link(jordan.id, to: WikiNote("Jordan.md"), inVault: "Wiki")
        let link = try #require(try test.wiki.links(of: jordan.id).first)
        let undo = try test.wiki.relink(link.id, to: WikiNote("People/Jordan.md"), inVault: "New Wiki")
        let changed = try #require(try test.wiki.links(of: jordan.id).first)
        #expect(changed.id == link.id && changed.note.relativePath == "People/Jordan.md" && changed.vaultName == "New Wiki")
        _ = try undo.applied(to: test.database)
        #expect(try test.wiki.links(of: jordan.id) == [link])
    }

    @Test func relinkingToANoteThatsLinkedAlreadyLeavesOne() throws {
        for path in ["Old.md", "New.md"] { try test.wiki.link(jordan.id, to: WikiNote(path), inVault: "Wiki") }
        let old = try #require(try test.wiki.links(of: jordan.id).first { $0.note.title == "Old" })
        let undo = try test.wiki.relink(old.id, to: WikiNote("New.md"), inVault: "Wiki")
        #expect(try links() == ["New.md"])
        _ = try undo.applied(to: test.database)
        #expect(try links() == ["New.md", "Old.md"])
    }

    @Test func removingALinkCanBeUndone() throws {
        for path in ["A.md", "B.md"] { try test.wiki.link(jordan.id, to: WikiNote(path), inVault: "Wiki") }
        let first = try #require(try test.wiki.links(of: jordan.id).first)
        let undo = try test.wiki.remove(first.id)
        #expect(try links() == ["B.md"])
        _ = try undo.applied(to: test.database)
        #expect(try links() == ["A.md", "B.md"])
    }

    /// Without the limit, a change that never arrives would hold up every other test.
    @Test(.timeLimit(.minutes(1))) func watchingSeesEveryChange() async throws {
        var updates = test.wiki.observeLinks(of: jordan.id).makeAsyncIterator()
        #expect(try await updates.next()?.isEmpty == true)
        try test.wiki.link(jordan.id, to: WikiNote("Zoning.md"), inVault: "Wiki")
        #expect(try await updates.next()?.map(\.note.title) == ["Zoning"])
    }
}

/// A made-up vault in a temporary folder.
final class TestWiki {
    private let directory: TemporaryDirectory
    let url: URL

    init(_ paths: [String]) throws {
        directory = try TemporaryDirectory()
        url = directory.url.appending(path: "Sample Wiki", directoryHint: .isDirectory)
        for path in paths {
            let file = url.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("Sample text.".utf8).write(to: file)
        }
    }

    func makeFolder(_ path: String) throws {
        try FileManager.default.createDirectory(at: url.appending(path: path), withIntermediateDirectories: true)
    }

    func move(_ path: String, to other: String) throws {
        try FileManager.default.moveItem(at: url.appending(path: path), to: url.appending(path: other))
    }

    /// Makes every note impossible to open.
    func lockNotes() throws {
        for path in try FileManager.default.subpathsOfDirectory(atPath: url.path) where path.hasSuffix(".md") {
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.appending(path: path).path)
        }
    }

    /// Every file and folder, with its size and the dates it was last changed.
    func snapshot() throws -> [String: String] {
        var found: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: url.path) + [""] {
            let values = try url.appending(path: path).resourceValues(forKeys: [.contentModificationDateKey, .attributeModificationDateKey, .fileSizeKey])
            found[path] = "\(values.contentModificationDate!.timeIntervalSince1970) \(values.attributeModificationDate!.timeIntervalSince1970) \(values.fileSize ?? 0)"
        }
        return found
    }
}
