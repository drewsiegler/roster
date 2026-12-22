import Foundation
import Observation
import RosterKit

/// The Obsidian vault that Drew chose in Settings. Roster remembers where the folder is, reads the names of the notes in
/// it, and never opens or writes one.
@MainActor
@Observable
final class WikiVault {
    enum Address: Equatable, Sendable {
        /// Opens the note in Obsidian.
        case url(URL)
        /// The vault is there and the note isn't.
        case missing
        /// It's there, and no link can open it. See ``WikiNote/url(inVault:)``.
        case unopenable
        /// No vault is chosen, or it can't be found now.
        case unavailable
    }

    /// The folder's name, which is what Obsidian calls the vault.
    private(set) var name: String?
    /// Runs when Drew chooses another vault, or none.
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        name = settings.wikiBookmark.flatMap { WikiBookmark(data: $0).name }
    }

    var isChosen: Bool { settings.wikiBookmark != nil }

    func choose(_ folder: URL) throws {
        guard WikiFolder.isThere(folder) else { throw WikiError.unavailable }
        settings.wikiBookmark = try WikiBookmark(folder).data
        name = folder.lastPathComponent
        onChange()
    }

    /// What Roster asks about a folder that Obsidian has never opened. Its notes can be linked, but Obsidian can't open them.
    static let notAVault = "That folder isn’t an Obsidian vault, because Obsidian hasn’t opened it as one. Choose the folder that has your notes, or use this one anyway."

    /// Links to notes stay, but they can't be opened until a vault is chosen again.
    func stopUsing() {
        settings.wikiBookmark = nil
        name = nil
        onChange()
    }

    /// Every note in the vault.
    func notes() async throws -> [WikiNote] {
        guard let notes = await visit({ try WikiFolder.find(in: $0) }) else { throw WikiError.unavailable }
        return notes
    }

    /// Which of these notes aren't where they were. Nil if the vault can't be looked in now.
    func missing(_ notes: [WikiNote]) async -> Set<WikiNote>? {
        await visit { folder in Set(notes.filter { !WikiFolder.has($0, in: folder) }) }
    }

    func address(of note: WikiNote) async -> Address {
        await visit { folder in
            guard WikiFolder.has(note, in: folder) else { return .missing }
            return note.url(inVault: folder.lastPathComponent).map(Address.url) ?? .unopenable
        } ?? .unavailable
    }

    /// Looks in the vault off the main thread, because it can be on a slow drive.
    private func visit<Result: Sendable>(_ work: @escaping @Sendable (URL) throws -> Result) async -> Result? {
        guard let data = settings.wikiBookmark else { return nil }
        let looking = Task.detached(priority: .userInitiated) { try WikiBookmark(data: data).visit(work) }
        guard let visit = try? await withTaskCancellationHandler(operation: { try await looking.value }, onCancel: { looking.cancel() }) else { return nil }
        // Drew may have chosen another vault in the meantime.
        if settings.wikiBookmark == data {
            if let renewed = visit.renewed { settings.wikiBookmark = renewed.data }
            if name != visit.name { name = visit.name }
        }
        return visit.result
    }
}

/// Where the vault is, in a form that still works after Roster quits. It only lets Roster read, so macOS itself refuses
/// if anything here ever tries to write.
struct WikiBookmark: Sendable {
    struct Visit<Result: Sendable>: Sendable {
        let result: Result
        let name: String
        /// Set if the folder was moved or renamed.
        let renewed: WikiBookmark?
    }

    let data: Data

    init(data: Data) { self.data = data }

    init(_ folder: URL) throws {
        data = try folder.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: [.nameKey])
    }

    /// The folder's name when this was made, without looking for the folder.
    var name: String? { URL.resourceValues(forKeys: [.nameKey], fromBookmarkData: data)?.name }

    /// Finds the folder and does something with it. It never asks Drew anything or connects a drive to get there.
    func visit<Result>(_ work: (URL) throws -> Result) throws -> Visit<Result> {
        var isStale = false
        let folder = try URL(
            resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale)
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        guard WikiFolder.isThere(folder) else { throw WikiError.unavailable }
        let result = try work(folder), current = folder.lastPathComponent
        return Visit(result: result, name: current, renewed: isStale || current != name ? try? WikiBookmark(folder) : nil)
    }
}
