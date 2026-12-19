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
    /// The ways to link them.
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
    private var types: [LinkType]
    private var repository: LinkRepository?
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

    /// These are chosen to start with, ahead of "leads" and "represents", so linking quickly doesn't say too much.
    private static let modest: Set<String> = [BuiltInLinkType.involvedIn.id, BuiltInLinkType.basedIn.id]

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
        label = labels.first { Self.modest.contains($0.typeID) } ?? labels.first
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
        types = []
        repository = nil
    }

    func moveLabel(by step: Int) { label = labels.moved(from: label, by: step) }

    private func countLinked() {
        guard case .record(let match) = target, let label else { return alreadyLinked = 0 }
        // Without a count the sheet only says less. Linking still leaves them alone.
        alreadyLinked = (try? repository?.alreadyLinked(ids, to: match.id, as: label)) ?? 0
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

    /// What tells the chosen record apart from others with its name.
    var targetDetail: String? {
        guard case .record(let match) = target else { return nil }
        let parts = [match.detail, match.isArchived ? "Archived" : nil].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// How many records can get the link. A record is never linked to itself.
    private var linkable: Int {
        if case .record(let match) = target { ids.count { $0 != match.id } } else { ids.count }
    }

    /// Someone can have more than one link that's already over.
    private var isAllLinked: Bool { alreadyLinked >= linkable && !draft.isOver }

    var canLink: Bool { label != nil && !isAllLinked }

    /// What Drew should know before linking.
    var note: String? {
        guard target != nil else { return nil }
        if labels.isEmpty { return "No link type fits these records. Add one in Roster → Settings → Link Types." }
        if isAllLinked { return linkable == 1 ? "These two are already linked this way." : "They're all linked this way already." }
        guard alreadyLinked > 0, !draft.isOver else { return nil }
        let count = "\(alreadyLinked.formatted()) of these \(linkable.formatted())"
        return alreadyLinked == 1
            ? "\(count) is already linked this way. It will stay as it is."
            : "\(count) are already linked this way. They will stay as they are."
    }
}

extension Linking: Equatable {
    nonisolated static func == (a: Linking, b: Linking) -> Bool { a === b }
}
