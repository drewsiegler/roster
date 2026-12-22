import RosterKit

/// Setting follow-ups, and getting them done.
extension RecordsModel {
    var canSetFollowUp: Bool { !targets.isEmpty }
    var canFinishFollowUp: Bool { targets.contains { $0.followUpOn != nil } }

    /// The filter for overdue follow-ups.
    var isOnlyOverdue: Bool {
        get { query.overdueOn != nil }
        set { query.overdueOn = newValue ? today : nil }
    }

    var canShowOnlyOverdue: Bool { section != .archive && spectrumIssueID == nil }

    /// The lists Roster keeps by itself never have anything from the Archive.
    var canIncludeArchived: Bool { section != .archive && query.smartList == nil }

    var includesArchived: Bool {
        get { query.scope == .includingArchived }
        set { query.scope = newValue ? .includingArchived : .active }
    }

    func askForFollowUp() {
        // A note may have just been typed.
        saveDrafts()
        let ids = targets.map(\.id)
        guard !ids.isEmpty else { return }
        attempt(Problem.reading) {
            let found = try records.matches(ids)
            sheet = .setFollowUp(FollowUpEntry(ids, current: ids.map { found[$0]?.followUp }))
        }
    }

    /// Opens Set Follow-up again if Roster locked before it was set.
    func resume(_ draft: FollowUpDraft) throws {
        let found = try records.matches(draft.ids)
        sheet = .setFollowUp(FollowUpEntry(resuming: draft, current: draft.ids.map { found[$0]?.followUp }))
    }

    /// - Returns: False if the day has to be put right first. The sheet says so.
    func save(_ entry: FollowUpEntry) -> Bool {
        do {
            let followUp = try entry.followUp()
            var isSaved = false
            change("Follow-up") {
                let change = try records.setFollowUp(followUp, for: entry.ids)
                isSaved = true
                return change
            }
            entry.isSaved = isSaved
            return isSaved
        } catch {
            entry.complaint = error.text
            return false
        }
    }

    /// Takes the follow-ups off. If it was one record's, Quick Log opens to say how it went.
    func finishFollowUps() {
        // The note may have just been typed, and it's what Quick Log starts with.
        saveDrafts()
        let targets = targets
        guard targets.contains(where: { $0.followUpOn != nil }) else { return }
        let ids = targets.map(\.id)
        // These lists are about to lose them all.
        if ids.count > 1, section == .followUps || isOnlyOverdue { selectRow(after: ids) }
        change("Follow-up Done") { try records.setFollowUp(nil, for: ids) }
        if ids.count == 1, detail?.row.followUpOn == nil { log(with: ids, summary: targets[0].followUpNote ?? "") }
    }
}
