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

    /// Closes the Merge sheet, or goes back to Find Duplicates….
    func leave(_ entry: MergeEntry) {
        guard let list = entry.list, !isClosed else { return sheet = nil }
        list.reload()
        sheet = .duplicates(list)
    }

    // MARK: Find Duplicates…

    /// Undo never says whose.
    static let notTheSameChange = "Not the Same"

    /// Among the kind of the list that's showing, or people.
    /// - Parameter kind: The kind showing, if it's nil.
    func askToFindDuplicates(of kind: RecordKind? = nil) {
        guard !isClosed else { return }
        saveDrafts()
        let kind: RecordKind = if let kind { kind } else if case .kind(let kind) = section { kind } else { .person }
        let merges = merges
        attempt(Problem.reading) { sheet = .duplicates(try DuplicatesList(kind: kind) { try merges.duplicates(of: $0) }) }
    }

    func askToMerge(_ list: DuplicatesList) {
        guard !isClosed, let group = list.selected else { return }
        let merges = merges
        do {
            sheet = .merge(try MergeEntry(try merges.suggested(group.ids), from: list) { try merges.preview($0) })
        } catch let error as MergeError {
            list.reload()
            list.complaint = error.complaint
        } catch {
            attempt(Problem.reading) { throw error }
        }
    }

    /// Remembers that the selected group isn't the same, so it isn't offered again. It can be undone.
    func keepApart(_ list: DuplicatesList) {
        guard !isClosed, let group = list.selected else { return }
        change(Self.notTheSameChange) { try merges.keepApart(group.ids) }
        list.remove(group)
    }

    /// - Returns: False if it couldn't be done. The sheet says why.
    func save(_ entry: MergeEntry) -> Bool {
        guard !isClosed else { return false }
        var complaint: String?, isMerged = false
        change(Self.mergeChange, writesNotes: true) {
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
