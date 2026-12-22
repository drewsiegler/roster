import RosterKit

/// Where people and orgs stand on issues. A change goes on top of the old one, and the old one stays in the history.
extension RecordsModel {
    /// Undo never says what or whose, because the menu bar can't be hidden from a screen share.
    static let stanceChange = "Stance"

    func issue(_ id: String) -> RecordMatch? { issues.first { $0.id == id } }

    /// The issues that can have a column for a kind. One that's in the Archive is offered only to take its column off.
    func offeredIssues(for kind: RecordKind) -> [RecordMatch] {
        kind.hasStances ? issues.filter { !$0.isArchived || isShown(.stance($0.id), in: kind) } : []
    }

    var canSetStance: Bool { !targets.isEmpty && targets.allSatisfy(\.kind.hasStances) }

    /// - Parameter issueID: The issue it starts with. Nil for the one whose Spectrum is open, or else the one that was
    ///   last used.
    func askForStance(on issueID: String? = nil) {
        guard !isClosed, canSetStance else { return }
        saveDrafts()
        let issueID = issueID ?? spectrumIssueID
        let issues = issues.filter { !$0.isArchived || $0.id == issueID }
        let start = issueID ?? lastIssueID ?? (issues.count == 1 ? issues[0].id : nil)
        sheet = .setStance(StanceEntry(
            targets.map(\.id), issues: issues, issueID: start.flatMap { id in issues.first { $0.id == id }?.id }, today: today, lookUp: lookUpStances))
    }

    /// Opens Set Stance again if Roster locked before it was set.
    func resume(_ draft: StanceDraft) throws {
        let issues = try stanceRepository.issues().filter { !$0.isArchived || $0.id == draft.issueID }
        sheet = .setStance(StanceEntry(resuming: draft, issues: issues, lookUp: lookUpStances))
    }

    private var lookUpStances: (String) -> [String: StanceLevel] {
        let repository = stanceRepository
        return { (try? repository.current(on: $0)) ?? [:] }
    }

    /// - Returns: False if something has to be put right first. The sheet says what.
    func save(_ entry: StanceEntry) -> Bool {
        guard let issue = entry.issue, let level = entry.level else { return false }
        var complaint: String?, issueID: String?
        change(Self.stanceChange) {
            do {
                let change = try stanceRepository.set(level, on: issue, for: entry.ids, note: entry.note, day: try entry.recordedOn() ?? today)
                issueID = change.issueIDs.first
                if change.isEmpty { complaint = "That’s their stance already. Add a note to record it again." }
                return change
            } catch let error as StanceError {
                complaint = error.complaint
                return StanceChange.none
            }
        }
        entry.complaint = complaint
        if let issueID { lastIssueID = issueID }
        entry.isSaved = issueID != nil
        return entry.isSaved
    }

    /// Records a stance dated today.
    func setStance(_ level: StanceLevel, on issueID: String, for ids: [String]) {
        guard !isClosed else { return }
        change(Self.stanceChange) { try stanceRepository.set(level, on: issueID, for: ids, day: today) }
        lastIssueID = issueID
    }

    // MARK: The history

    var canEditStances: Bool { detail != nil && !stances.isEmpty }

    func askToEditStances() {
        saveDrafts()
        if canEditStances { sheet = .editStances }
    }

    func askToDelete(_ stance: Stance) { sheet = .deleteStance(stance) }

    func delete(_ stance: Stance) {
        change(Self.stanceChange) { try stanceRepository.delete(stance.id) }
    }

    /// What deleting one does to where the open record stands now.
    func effectOfDeleting(_ stance: Stance) -> String {
        let history = stances.filter { $0.issue.id == stance.issue.id }, left = history.filter { $0.id != stance.id }
        guard let next = left.first else { return "It’s the only one, so their stance on “\(stance.issue.name)” will be Unknown." }
        let goesBack = history.first?.id == stance.id && next.level != stance.level
        return "Their stance on “\(stance.issue.name)” \(goesBack ? "goes back to" : "stays") \(next.level.title)."
    }
}

extension StanceError {
    /// What to tell Drew.
    var complaint: String {
        switch self {
        case .inTheFuture: "That day hasn’t come yet. A stance can’t be dated after today."
        case .invalidDate: "Type a date like \(TypedDate.text(.now, isDay: true))."
        case .wrongKind: "Only people and orgs can have a stance. Select one of those first."
        case .gone: "That issue was deleted. Choose another one."
        case .emptyName: "Type a name for the new issue."
        case .inTheArchive: "An issue with that name is in the Archive. Restore it first, or use another name."
        }
    }
}
