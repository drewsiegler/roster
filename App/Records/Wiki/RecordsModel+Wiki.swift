import Foundation
import RosterKit

/// Links from records to notes in Drew's Obsidian vault. They go one way: nothing here puts anything in the vault.
extension RecordsModel {
    var canLinkNote: Bool { !isClosed && detail != nil }
    var canEditNotes: Bool { canLinkNote && !linkedNotes.isEmpty }

    func isMissing(_ link: LinkedNote) -> Bool { missingNotes?.contains(link.note) == true }

    /// Looks for the open record's notes in the vault, off the main thread.
    func checkNotes() {
        noteCheck?.cancel()
        let notes = linkedNotes.map(\.note)
        guard !isClosed, !notes.isEmpty, let wiki else {
            missingNotes = nil
            isCheckingNotes = false
            return
        }
        isCheckingNotes = true
        noteCheck = Task { [weak self] in
            let missing = await wiki.missing(notes)
            guard let self, !Task.isCancelled, !isClosed else { return }
            isCheckingNotes = false
            if missingNotes != missing { missingNotes = missing }
        }
    }

    /// - Parameter old: A link to point at another note, instead of making a new one.
    func askToLinkNote(insteadOf old: LinkedNote? = nil) {
        guard canLinkNote, let detail else { return }
        saveDrafts()
        let linking = NoteLinking(recordID: detail.id, linked: linkedNotes, insteadOf: old)
        sheet = .linkNote(linking)
        linking.read(wiki)
    }

    func askToEditNotes() {
        guard canEditNotes else { return }
        saveDrafts()
        sheet = .editNotes
    }

    /// Asks for the vault's folder from the sheet, for when none is chosen or it was moved out of reach.
    func chooseVault(for linking: NoteLinking) async {
        guard let folder = await chooseWiki(), !isClosed, sheet == .linkNote(linking) else { return }
        if WikiFolder.isVault(folder) { use(folder, for: linking) } else { linking.ask(about: folder) }
    }

    /// Uses the folder that isn't a vault, because Drew said to.
    func useAnyway(for linking: NoteLinking) {
        guard !isClosed, let folder = linking.doubtful else { return }
        use(folder, for: linking)
    }

    private func use(_ folder: URL, for linking: NoteLinking) {
        guard let wiki else { return }
        attempt(Problem.vault) { try wiki.choose(folder) }
        linking.read(wiki)
    }

    /// Makes or changes the link with the highlighted note, and closes the sheet.
    func finish(_ linking: NoteLinking) {
        guard let note = linking.choice else { return }
        if let old = linking.old { relink(old, to: note) } else { link(note, to: linking.recordID) }
        sheet = nil
    }

    func link(_ note: WikiNote, to recordID: String) {
        change("Link Note") { try wikiRepository.link(recordID, to: note, inVault: wiki?.name ?? "") }
    }

    private func relink(_ link: LinkedNote, to note: WikiNote) {
        change("Relink Note") { try wikiRepository.relink(link.id, to: note, inVault: wiki?.name ?? "") }
    }

    /// Takes the link off the record. The note itself stays as it is.
    func remove(_ link: LinkedNote) {
        change("Remove Note") { try wikiRepository.remove(link.id) }
    }

    /// Opens the note in Obsidian. It's looked for first, because Obsidian would only say that it isn't there.
    func open(_ link: LinkedNote) async {
        guard !isClosed else { return }
        let address = await wiki?.address(of: link.note) ?? .unavailable
        guard !isClosed else { return }
        switch address {
        case .url(let url): if !openURL(url) { problem = Problem.obsidian }
        case .missing:
            checkNotes()
            await noteCheck?.value
        case .unopenable: problem = Problem.numberSign
        case .unavailable: problem = wiki?.isChosen == true ? Problem.vault : Problem.noVault
        }
    }
}

extension RecordsModel.Problem {
    static let obsidian = "Roster couldn’t open that note. Check that Obsidian is installed, then try again."
    static let numberSign = "Obsidian can’t open a note from another app if there’s a # in its name or its folder’s name. Take the # out in Obsidian, then come back and choose Relink…."
    static let vault = "Roster can’t find your Obsidian vault. If it’s on another drive, connect it. If you moved it, choose it again in Roster → Settings → Obsidian."
    static let noVault = "Roster doesn’t know where your Obsidian vault is. Choose it in Roster → Settings → Obsidian."
}
