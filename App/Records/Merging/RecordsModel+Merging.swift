import RosterKit

/// Making several records into one. Only Drew starts it.
extension RecordsModel {
    /// Undo never says whose.
    static let mergeChange = "Merge"

    var canMerge: Bool {
        let targets = targets
        return (2...Merge.limit).contains(targets.count) && Set(targets.map(\.kind)).count == 1 && targets.allSatisfy { $0.archivedAt == nil }
    }

    func askToMerge() {
        guard !isClosed, canMerge else { return }
        saveDrafts()
        let ids = targets.map(\.id), merges = merges
        attempt(Problem.reading) { sheet = .merge(try MergeEntry(try merges.suggested(ids)) { try merges.preview($0) }) }
    }

    /// - Returns: False if it couldn't be done. The sheet says why.
    func save(_ entry: MergeEntry) -> Bool {
        guard !isClosed else { return false }
        var complaint: String?, isMerged = false
        change(Self.mergeChange) {
            do {
                let change = try merges.merge(entry.merge)
                isMerged = true
                return change
            } catch let error as MergeError {
                complaint = error.complaint
                return RowsChange.none
            }
        }
        entry.complaint = complaint
        guard isMerged else { return false }
        if entry.kind == .issue { issuesMerged(Set(entry.merge.ids).subtracting([entry.merge.kept]), into: entry.merge.kept) }
        selection = [entry.merge.kept]
        return true
    }
}

extension MergeError {
    /// What to tell Drew.
    var complaint: String {
        switch self {
        case .needsTwo: "Select at least two records to merge."
        case .tooMany: "Merge up to \(Merge.limit) records at a time."
        case .differentKinds: "Only records of one kind can be merged."
        case .archived: "One of them is in the Archive now. Restore it to merge it."
        case .gone: "One of them was deleted. Close this, then select them again."
        }
    }
}
