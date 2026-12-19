import Foundation
import Observation
import RosterKit

/// The link types in Settings. `RecordsModel` owns it, so locking empties it even if the Settings window is open.
@MainActor
@Observable
final class LinkTypesModel {
    enum Sheet: Identifiable, Equatable {
        case add, rename(LinkType)

        var id: String {
            switch self {
            case .add: "add"
            case .rename(let type): type.id
            }
        }
    }

    private(set) var types: [LinkTypeUse] = []
    /// A type's ID.
    var selection: String?
    var sheet: Sheet?
    /// Something that went wrong, in words for Drew.
    private(set) var problem: String?
    @ObservationIgnored private let repository: LinkRepository
    @ObservationIgnored private var isClosed = false

    var selected: LinkTypeUse? { types.first { $0.id == selection } }

    init(_ repository: LinkRepository) { self.repository = repository }

    /// Keeps `types` up to date while the tab shows. Ends when Roster locks.
    func follow() async {
        do {
            for try await types in repository.observeTypes() where !isClosed { self.types = types }
        } catch {
            if !isClosed { problem = RecordsModel.Problem.reading }
        }
    }

    func close() {
        isClosed = true
        types = []
        selection = nil
        sheet = nil
        problem = nil
    }

    // MARK: Changes

    /// Adds a type, or gives one a new name.
    /// - Returns: What's wrong, or nil if it's saved.
    func save(_ draft: LinkTypeDraft, renaming type: LinkType? = nil) -> String? {
        if let complaint = draft.complaint { return complaint }
        do {
            if let type {
                try repository.renameType(type.id, name: draft.name, inverseName: draft.inverseName)
            } else {
                selection = try repository.addType(
                    name: draft.name, inverseName: draft.inverseName, isSymmetric: draft.isSymmetric,
                    fromKinds: draft.fromKinds, toKinds: draft.toKinds).id
            }
            return nil
        } catch LinkError.sameFromBothSides where type == nil {
            return "Use different words for each side, or check “It reads the same from both sides”."
        } catch {
            return Self.complaint(error)
        }
    }

    func setHidden(_ isHidden: Bool, _ id: String) {
        attempt { try repository.setHidden(isHidden, type: id) }
    }

    func renameSelected() {
        if let selected { sheet = .rename(selected.type) }
    }

    /// Moves to the next type, so the keyboard keeps its place.
    func deleteSelected() {
        guard let index = types.firstIndex(where: { $0.id == selection }), types[index].canDelete else { return }
        let next = types.indices.contains(index + 1) ? index + 1 : index - 1
        let nextID = types.indices.contains(next) ? types[next].id : nil
        attempt {
            try repository.deleteType(types[index].id)
            selection = nextID
        }
    }

    private func attempt(_ work: () throws -> Void) {
        problem = nil
        do { try work() } catch { problem = Self.complaint(error) }
    }

    private static func complaint(_ error: any Error) -> String {
        (error as? LinkError)?.complaint ?? RecordsModel.Problem.saving
    }
}

/// What the sheets that add and rename link types ask for.
struct LinkTypeDraft: Equatable {
    var name = ""
    var inverseName = ""
    var isSymmetric = false
    /// A symmetric type uses these for both sides.
    var fromKinds: Set<RecordKind> = [.person]
    var toKinds: Set<RecordKind> = [.person]

    init() {}

    init(_ type: LinkType) {
        name = type.name
        inverseName = type.inverseName
        isSymmetric = type.isSymmetric
        fromKinds = type.fromKinds ?? Set(RecordKind.allCases)
        toKinds = type.toKinds ?? Set(RecordKind.allCases)
    }

    /// What's missing.
    var complaint: String? {
        if Self.isBlank(name) { return "Type how it reads." }
        if !isSymmetric, Self.isBlank(inverseName) { return "Type how it reads from the other side." }
        if fromKinds.isEmpty || (!isSymmetric && toKinds.isEmpty) { return "Choose at least one kind for each side." }
        return nil
    }

    /// How links like this will read, like "Person · mentors · Person".
    var examples: [String] {
        guard let from = Self.first(of: fromKinds), let to = isSymmetric ? from : Self.first(of: toKinds) else { return [] }
        let names = isSymmetric ? [(from, name, to)] : [(from, name, to), (to, inverseName, from)]
        return names.filter { !Self.isBlank($0.1) }
            .map { "\($0.0.singular) · \($0.1.trimmingCharacters(in: .whitespacesAndNewlines)) · \($0.2.singular)" }
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
    private static func first(of kinds: Set<RecordKind>) -> RecordKind? { RecordKind.allCases.first(where: kinds.contains) }
}

extension LinkType {
    /// How it reads from both sides, like "member of / members".
    var readsText: String { isSymmetric ? name : "\(name) / \(inverseName)" }

    /// What it links, like "Person → Org".
    var kindsText: String {
        func text(_ kinds: Set<RecordKind>?) -> String {
            kinds.map { kinds in RecordKind.allCases.filter(kinds.contains).map(\.singular).joined(separator: ", ") } ?? "Any"
        }
        return "\(text(fromKinds)) \(isSymmetric ? "↔" : "→") \(text(toKinds))"
    }
}
