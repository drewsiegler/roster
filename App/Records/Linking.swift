import Foundation
import Observation
import RosterKit

/// What the Link sheet is asking: first who to link to, and then how. `RecordsModel` calls `forget()` when the sheet
/// closes.
@MainActor
@Observable
final class Linking {
    enum Target: Hashable {
        case record(RecordMatch)
        case new(RecordKind, name: String)
    }

    /// The records to link.
    let ids: [String]
    let search: RecordSearch
    /// Nil until Drew chooses one.
    private(set) var target: Target?
    /// The ways to link them. The first is chosen to start with.
    private(set) var labels: [LinkLabel] = []
    var label: LinkLabel? {
        didSet { countLinked() }
    }
    var draft = LinkDraft() {
        didSet { if draft != oldValue { complaint = nil } }
    }
    /// What's wrong with the details.
    var complaint: String?

    /// The record's name, if there's only one.
    private var name: String?
    private let kinds: Set<RecordKind>
    private let types: [LinkType]
    private let repository: LinkRepository
    /// How many of the records have this link already.
    private var alreadyLinked = 0

    init(_ rows: [RecordRow], _ repository: LinkRepository, search: RecordSearch) throws {
        ids = rows.map(\.id)
        name = rows.count == 1 ? rows[0].name : nil
        kinds = Set(rows.map(\.kind))
        types = try repository.types()
        self.repository = repository
        self.search = search
    }

    // MARK: Choosing

    func choose(_ choice: RecordSearch.Choice) {
        let kind: RecordKind
        switch choice {
        case .record(let match):
            target = .record(match)
            kind = match.kind
        case .new(let new):
            guard let name = search.newName else { return }
            target = .new(new, name: name)
            kind = new
        }
        labels = LinkType.labels(in: types, from: kinds, to: kind)
        label = labels.first
    }

    /// Goes back to the first question.
    func chooseAgain() {
        target = nil
        labels = []
        label = nil
        complaint = nil
    }

    /// Lets go of every name and whatever was typed.
    func forget() {
        chooseAgain()
        search.forget()
        draft = LinkDraft()
        name = nil
    }

    func moveLabel(by step: Int) { label = labels.moved(from: label, by: step) }

    private func countLinked() {
        guard case .record(let match) = target, let label else { return alreadyLinked = 0 }
        // Without a count the sheet only says less. Linking still leaves them alone.
        alreadyLinked = (try? repository.alreadyLinked(ids, to: match.id, as: label)) ?? 0
    }

    // MARK: What it says

    private var subject: String { name.map { "“\($0)”" } ?? "\(ids.count.formatted()) Records" }

    var title: String {
        switch target {
        case nil: "Link \(subject) to…"
        case .record(let match): "Link \(subject) to “\(match.name)”"
        case .new(let kind, let name): "Link \(subject) to “\(name)”, a new \(kind.singular.lowercased())"
        }
    }

    /// How many records can get the link. A record is never linked to itself.
    private var linkable: Int {
        if case .record(let match) = target { ids.count { $0 != match.id } } else { ids.count }
    }

    /// True for a link that's already over. Someone can have more than one of those.
    private var isPast: Bool {
        guard let end = try? draft.details.endedOn else { return false }
        return end < Timestamp.day(from: .now)
    }

    private var isAllLinked: Bool { alreadyLinked >= linkable && !isPast }

    var canLink: Bool { label != nil && !isAllLinked }

    /// What Drew should know before linking.
    var note: String? {
        guard target != nil else { return nil }
        if labels.isEmpty { return "No link type fits these records. Add one in Roster → Settings → Link Types." }
        if isAllLinked { return linkable == 1 ? "These two are already linked this way." : "They're all linked this way already." }
        guard alreadyLinked > 0, !isPast else { return nil }
        let count = "\(alreadyLinked.formatted()) of these \(linkable.formatted())"
        return alreadyLinked == 1
            ? "\(count) is already linked this way. It will stay as it is."
            : "\(count) are already linked this way. They will stay as they are."
    }
}

extension Linking: Equatable {
    nonisolated static func == (a: Linking, b: Linking) -> Bool { a === b }
}
