import RosterKit

/// What's half done in a sheet when Roster locks, and opening it again after.
extension RecordsModel {
    /// Keeps what's in the sheet, because Roster is about to lock.
    func keepDraft() {
        // Its sheet just hasn't closed yet.
        if let sheet, sheet.isSaved { return clearDraft(of: sheet) }
        attempt(Problem.saving) {
            switch sheet {
            case .log(let logging) where logging.isWorthKeeping: try sheetDrafts.save(logging.draft)
            case .setStance(let entry) where entry.isWorthKeeping: try sheetDrafts.save(entry.draft)
            case .setFollowUp(let entry) where entry.isWorthKeeping: try sheetDrafts.save(entry.draft)
            default: break
            }
        }
    }

    /// Opens the sheet again if Roster locked before it was saved. Only one can be open, so there's only one draft.
    func resumeDraft() {
        attempt(Problem.reading) {
            if let draft = try sheetDrafts.load() {
                try resume(draft)
            } else if let draft = try sheetDrafts.loadStance() {
                try resume(draft)
            } else if let draft = try sheetDrafts.loadFollowUp() {
                try resume(draft)
            }
        }
    }

    /// Saved or thrown away, so it doesn't come back.
    func clearDraft(of sheet: Sheet) {
        guard let kind = sheet.interruptedDraft else { return }
        attempt(Problem.saving) { try sheetDrafts.clear(kind) }
    }
}

private extension RecordsModel.Sheet {
    @MainActor var isSaved: Bool {
        switch self {
        case .log(let logging): logging.isSaved
        case .setStance(let entry): entry.isSaved
        case .setFollowUp(let entry): entry.isSaved
        default: false
        }
    }

    /// The kind of draft it was opened with, if Roster locked before it was saved.
    @MainActor var interruptedDraft: DraftRepository.Kind? {
        switch self {
        case .log(let logging) where logging.wasInterrupted: .log
        case .setStance(let entry) where entry.wasInterrupted: .stance
        case .setFollowUp(let entry) where entry.wasInterrupted: .followUp
        default: nil
        }
    }
}
