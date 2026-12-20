import Foundation
import Observation
import RosterKit

/// What Drew is choosing in Merge…. `RecordsModel` calls `forget()` when the sheet closes.
@MainActor
@Observable
final class MergeEntry {
    private(set) var merge: Merge
    /// Nil once it's forgotten.
    private(set) var preview: MergePreview?
    /// What has to be put right, until something changes.
    var complaint: String?
    /// Where it came from, which it goes back to.
    @ObservationIgnored let list: DuplicatesList?
    @ObservationIgnored private let lookUp: (Merge) throws -> MergePreview

    /// - Parameter lookUp: What a merge would do.
    init(_ merge: Merge, from list: DuplicatesList? = nil, lookUp: @escaping (Merge) throws -> MergePreview) throws {
        self.merge = merge
        self.list = list
        self.lookUp = lookUp
        preview = try lookUp(merge)
    }

    var kind: RecordKind? { preview?.records.first?.kind }

    /// The record that stays. Choosing another one starts every choice over, on its values.
    var kept: String {
        get { merge.kept }
        set {
            guard newValue != merge.kept else { return }
            merge.kept = newValue
            merge.choices = [:]
            complaint = nil
            preview = try? lookUp(merge)
        }
    }

    /// The record whose value is used.
    func choice(for conflict: Merge.Conflict) -> String {
        if let id = merge.choices[conflict.column], conflict.values[id] != nil { return id }
        if conflict.values[kept] != nil { return kept }
        return preview?.records.first { conflict.values[$0.id] != nil }?.id ?? kept
    }

    func choose(_ id: String, for conflict: Merge.Conflict) {
        merge.choices[conflict.column] = id
        complaint = nil
    }

    func options(for conflict: Merge.Conflict) -> [Merge.Option] { preview?.options(for: conflict, kept: kept) ?? [] }

    func forget() {
        preview = nil
        merge.choices = [:]
        complaint = nil
    }
}

extension MergeEntry: Equatable {
    nonisolated static func == (a: MergeEntry, b: MergeEntry) -> Bool { a === b }
}
