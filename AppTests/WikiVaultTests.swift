import AppKit
import RosterKit
import Testing
@testable import Roster

/// The Obsidian vault that Drew chose. Roster remembers where it is, and only reads the names in it.
@MainActor
struct WikiVaultTests {
    private let test: TestVault
    private let suite = "RosterTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let folder: URL
    private let wiki: WikiVault

    init() throws {
        test = try TestVault()
        defaults = try #require(UserDefaults(suiteName: suite))
        folder = test.folder.appending(path: "Sample Wiki", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(path: "People"), withIntermediateDirectories: true)
        for path in ["Zoning.md", "People/Jordan Example.md"] { try Data("Sample text.".utf8).write(to: folder.appending(path: path)) }
        wiki = WikiVault(settings: AppSettings(defaults: defaults))
    }

    private let zoning = WikiNote("Zoning.md"), gone = WikiNote("Gone.md")

    @Test func thereIsNoVaultUntilDrewChoosesOne() async throws {
        #expect(!wiki.isChosen && wiki.name == nil)
        #expect(await wiki.missing([zoning]) == nil)
        #expect(await wiki.address(of: zoning) == .unavailable)
        await #expect(throws: WikiError.unavailable) { try await wiki.notes() }
    }

    @Test func aVaultIsRememberedAndNothingElseIs() async throws {
        try wiki.choose(folder)
        #expect(wiki.isChosen && wiki.name == "Sample Wiki")
        _ = try await wiki.notes()
        _ = await wiki.address(of: zoning)
        #expect(defaults.persistentDomain(forName: suite)?.keys.sorted() == ["wikiBookmark"])
        let next = WikiVault(settings: AppSettings(defaults: defaults))
        #expect(next.name == "Sample Wiki")
        #expect(Set(try await next.notes()) == [zoning, WikiNote("People/Jordan Example.md")])
    }

    @Test func notesThatArentThereAreMissing() async throws {
        try wiki.choose(folder)
        #expect(await wiki.missing([zoning, gone]) == [gone])
        #expect(await wiki.address(of: gone) == .missing)
        #expect(await wiki.address(of: zoning) == .url(try #require(URL(string: "obsidian://open?vault=Sample%20Wiki&file=Zoning.md"))))
    }

    /// Obsidian goes by the folder's name now, not by its name when Drew chose it.
    @Test func aRenamedVaultIsFollowed() async throws {
        try wiki.choose(folder)
        try FileManager.default.moveItem(at: folder, to: test.folder.appending(path: "New Wiki"))
        #expect(await wiki.address(of: zoning) == .url(try #require(URL(string: "obsidian://open?vault=New%20Wiki&file=Zoning.md"))))
        #expect(wiki.name == "New Wiki")
        #expect(WikiVault(settings: AppSettings(defaults: defaults)).name == "New Wiki")
    }

    /// A drive that isn't connected says nothing about the notes on it.
    @Test func aVaultThatCantBeFoundDoesntCallItsNotesMissing() async throws {
        try wiki.choose(folder)
        try FileManager.default.removeItem(at: folder)
        #expect(await wiki.missing([zoning]) == nil)
        #expect(await wiki.address(of: zoning) == .unavailable)
        await #expect(throws: WikiError.unavailable) { try await wiki.notes() }
        #expect(wiki.isChosen && wiki.name == "Sample Wiki")
    }

    @Test func stoppingForgetsTheVault() throws {
        var changes = 0
        wiki.onChange = { changes += 1 }
        try wiki.choose(folder)
        wiki.stopUsing()
        #expect(!wiki.isChosen && wiki.name == nil && changes == 2)
        #expect(defaults.persistentDomain(forName: suite)?["wikiBookmark"] == nil)
    }

    @Test func somethingThatIsntAFolderIsRefused() {
        #expect(throws: (any Error).self) { try wiki.choose(folder.appending(path: "Zoning.md")) }
        #expect(!wiki.isChosen)
    }

    /// The real panel, which would otherwise stay open over the lock screen.
    @Test func settingsAskAboutAFolderThatIsntAVault() async throws {
        let app = try TestApp(), folder = folder
        app.model.panels.chooseWiki = { folder }
        let window = TestWindow(ObsidianSettingsView().frame(width: 520).environment(app.model))
        #expect(try await eventually { window.shows("Choose Vault…") })
        try window.click("Choose Vault…")
        #expect(try await eventually { window.shows("isn’t an Obsidian vault") })
        #expect(!app.model.wiki.isChosen)
        try window.click("Use It Anyway")
        #expect(try await eventually { app.model.wiki.name == "Sample Wiki" && !window.shows("isn’t an Obsidian vault") })
        // A real one asks nothing.
        try FileManager.default.createDirectory(at: folder.appending(path: ".obsidian"), withIntermediateDirectories: true)
        app.model.wiki.stopUsing()
        #expect(try await eventually { window.shows("Choose Vault…") })
        try window.click("Choose Vault…")
        #expect(try await eventually { app.model.wiki.isChosen })
        #expect(!window.shows("isn’t an Obsidian vault"))
        window.close()
    }

    @Test func lockingClosesTheFolderPanel() async throws {
        let app = try TestApp()
        let panels = app.model.panels
        let asking = Task { await panels.chooseWiki() }
        #expect(try await eventually { panels.panel?.isVisible == true })
        let panel = try #require(panels.panel as? NSOpenPanel)
        #expect(panel.canChooseDirectories && !panel.canChooseFiles && !panel.canCreateDirectories)
        app.model.lock(.menu)
        #expect(await asking.value == nil)
        #expect(!panel.isVisible)
    }
}
