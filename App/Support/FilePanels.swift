import AppKit

/// Open and save panels that close when Roster locks.
@MainActor
final class FilePanels {
    /// Replaced in tests, which can't click a panel.
    lazy var chooseFile: (_ folder: URL) async -> URL? = { [unowned self] in await openFile(startingIn: $0) }
    lazy var chooseDestination: (_ name: String) async -> URL? = { [unowned self] in await saveFile(named: $0) }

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

    private func saveFile(named name: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.message = "The backup is encrypted. Your recovery key opens it."
        panel.prompt = "Export"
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
