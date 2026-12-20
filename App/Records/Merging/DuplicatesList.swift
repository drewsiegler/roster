import Foundation
import Observation
import RosterKit

/// What Find Duplicates… shows. `RecordsModel` calls `forget()` when the sheet closes.
@MainActor
@Observable
final class DuplicatesList {
    /// Changing it looks again.
    var kind: RecordKind {
        didSet { if kind != oldValue { reload() } }
    }
    private(set) var groups: [DuplicateGroup] = []
    var selection: DuplicateGroup.ID?
    /// What went wrong, until the list changes.
    var complaint: String?
    @ObservationIgnored private let lookUp: (RecordKind) throws -> [DuplicateGroup]

    /// - Parameter lookUp: The groups for a kind.
    init(kind: RecordKind, lookUp: @escaping (RecordKind) throws -> [DuplicateGroup]) throws {
        self.kind = kind
        self.lookUp = lookUp
        groups = try lookUp(kind)
        selection = groups.first?.id
    }

    var selected: DuplicateGroup? { groups.first { $0.id == selection } }

    /// Looks again, keeping the same group selected if it's still there.
    func reload() {
        let index = groups.firstIndex { $0.id == selection }
        do {
            groups = try lookUp(kind)
        } catch {
            groups = []
            complaint = "Roster couldn’t look for duplicates. Close this and try again."
        }
        if selected == nil { selection = groups.isEmpty ? nil : groups[min(index ?? 0, groups.count - 1)].id }
    }

    /// Takes a group off the list and selects the next one.
    func remove(_ group: DuplicateGroup) {
        guard let index = groups.firstIndex(of: group) else { return }
        groups.remove(at: index)
        complaint = nil
        if selection == group.id { selection = groups.isEmpty ? nil : groups[min(index, groups.count - 1)].id }
    }

    func forget() {
        groups = []
        selection = nil
        complaint = nil
    }
}

extension DuplicatesList: Equatable {
    nonisolated static func == (a: DuplicatesList, b: DuplicatesList) -> Bool { a === b }
}
