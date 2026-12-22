import AppKit
import UniformTypeIdentifiers

/// Open and save panels that close when Roster locks.
@MainActor
final class FilePanels {
    /// Replaced in tests, which can't click a panel.
    lazy var chooseFile: (_ folder: URL) async -> URL? = { [unowned self] in await openFile(startingIn: $0) }
    lazy var chooseDestination: (_ name: String) async -> URL? = { [unowned self] in await saveFile(named: $0) }
    lazy var chooseSpreadsheet: () async -> URL? = { [unowned self] in await openSpreadsheet() }
    lazy var chooseCards: () async -> [URL] = { [unowned self] in await openCards() }
    lazy var chooseEmail: () async -> URL? = { [unowned self] in await openEmail() }
    lazy var chooseExport: (_ name: String, _ type: UTType) async -> URL? = { [unowned self] in await saveExport(named: $0, type: $1) }
    lazy var chooseWiki: () async -> URL? = { [unowned self] in await openWiki() }

    private(set) var panel: NSSavePanel?

    func cancel() {
        panel?.cancel(nil)
        panel = nil
    }

    private func openFile(startingIn folder: URL) async -> URL? {
        let panel = NSOpenPanel()
        panel.directoryURL = folder
        panel.message = "Choose a Roster backup."
        panel.prompt = "Choose"
        return await show(panel)
    }

    /// Excel and Numbers files can be chosen too, so Roster can say how to save them as CSV.
    private func openSpreadsheet() async -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText, .spreadsheet]
        panel.message = "Choose a spreadsheet saved as CSV."
        panel.prompt = "Import"
        return await show(panel)
    }

    private func openCards() async -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.vCard]
        panel.allowsMultipleSelection = true
        panel.message = "Choose contact cards. In Contacts, select people, then choose File → Export → Export vCard…."
        panel.prompt = "Import"
        guard await show(panel) != nil else { return [] }
        return panel.urls
    }

    private func openEmail() async -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.emailMessage]
        panel.message = "Choose an email saved as a file. Roster reads who it’s from and to, its date and its subject, never the message."
        panel.prompt = "Log"
        return await show(panel)
    }

    private func saveFile(named name: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.message = "The backup is encrypted. Your recovery key opens it."
        panel.prompt = "Export"
        return await show(panel)
    }

    private func saveExport(named name: String, type: UTType) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        panel.message = "This file isn’t encrypted. Anyone who can open it can read it."
        panel.prompt = "Export"
        return await show(panel)
    }

    private func openWiki() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.message = "Choose your Obsidian vault’s folder. Roster only reads the names of the notes in it."
        panel.prompt = "Choose"
        return await show(panel)
    }

    private func show(_ panel: NSSavePanel) async -> URL? {
        cancel()
        self.panel = panel
        let response = await panel.begin()
        if self.panel === panel { self.panel = nil }
        return response == .OK ? panel.url : nil
    }
}
