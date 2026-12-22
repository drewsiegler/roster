import Foundation
import Observation
import RosterKit

/// Choosing a note for a record. It holds the name of every note in the vault, so it's made for one sheet, and
/// `RecordsModel` calls `forget()` when that closes.
@MainActor
@Observable
final class NoteLinking {
    enum Step { case noVault, notAVault, reading, ready, unavailable }

    private(set) var step = Step.reading
    let recordID: String
    /// The link to point at another note, if that's what this is for. Nil once it's forgotten.
    private(set) var old: LinkedNote?
    let isRelinking: Bool
    var text = "" {
        didSet { if text != oldValue { find() } }
    }
    private(set) var matches: [WikiNote] = []
    /// A folder Drew chose that Obsidian has never opened, until Drew says to use it anyway.
    private(set) var doubtful: URL?
    /// The highlighted one. It starts on the best match.
    var choice: WikiNote?

    @ObservationIgnored private(set) var work: Task<Void, Never>?
    private var index = WikiNoteIndex.empty
    /// Notes that the record has already.
    @ObservationIgnored private var linked: Set<WikiNote>
    @ObservationIgnored private var isForgotten = false

    init(recordID: String, linked: [LinkedNote], insteadOf old: LinkedNote? = nil) {
        self.recordID = recordID
        self.old = old
        isRelinking = old != nil
        self.linked = Set(linked.map(\.note))
        // A renamed note often starts the same.
        text = old?.note.title ?? ""
    }

    var holdsNames: Bool { !index.isEmpty || !linked.isEmpty }

    /// Asks about a folder that isn't a vault.
    func ask(about folder: URL) {
        guard !isForgotten else { return }
        work?.cancel()
        doubtful = folder
        step = .notAVault
    }

    /// Reads the names of the notes.
    func read(_ wiki: WikiVault?) {
        doubtful = nil
        if let wiki, wiki.isChosen {
            read { try await wiki.notes() }
        } else {
            step = .noVault
        }
    }

    func read(_ notes: @escaping @Sendable () async throws -> [WikiNote]) {
        work?.cancel()
        guard !isForgotten else { return }
        step = .reading
        work = Task { [weak self] in
            let index = try? await Self.index(of: notes)
            guard let self, !Task.isCancelled, !isForgotten else { return }
            self.index = index ?? .empty
            step = index == nil ? .unavailable : .ready
            find()
            // Nothing is like the old name, so every note is offered.
            if let old, matches.isEmpty, text == old.note.title { text = "" }
        }
    }

    /// Moves the highlight. It stops at the ends.
    func move(by step: Int) { choice = matches.moved(from: choice, by: step) }

    /// Lets go of every name. macOS can keep a closed sheet, and what its views hold, for as long as it likes.
    func forget() {
        isForgotten = true
        work?.cancel()
        index = .empty
        linked = []
        doubtful = nil
        old = nil
        text = ""
        matches = []
        choice = nil
    }

    private func find() {
        let found = index.matches(text, limit: Self.limit + linked.count)
        matches = Array(found.filter { !linked.contains($0) }.prefix(Self.limit))
        choice = matches.first
    }

    private static let limit = 50

    /// Off the main thread, because sorting thousands of names takes a moment.
    nonisolated private static func index(of notes: @Sendable () async throws -> [WikiNote]) async throws -> WikiNoteIndex {
        WikiNoteIndex(try await notes())
    }
}

extension NoteLinking: Equatable {
    nonisolated static func == (a: NoteLinking, b: NoteLinking) -> Bool { a === b }
}
