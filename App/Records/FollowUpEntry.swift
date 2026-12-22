import Foundation
import Observation
import RosterKit

/// What's typed in Set Follow-up…. `RecordsModel` calls `forget()` when the sheet closes.
@MainActor
@Observable
final class FollowUpEntry {
    let ids: [String]
    /// True if Roster locked before it was set.
    let wasInterrupted: Bool
    /// How many of them have a follow-up that isn't shown here, and would lose it.
    let replaces: Int
    var day = "" {
        didSet { if day != oldValue { complaint = nil } }
    }
    var note = ""
    /// What's wrong with the day, until it changes.
    var complaint: String?
    /// True if they started with a follow-up, so emptying the day takes it off.
    @ObservationIgnored private let hadOne: Bool
    /// What it opened with.
    @ObservationIgnored private var start: FollowUpDraft?

    /// - Parameters:
    ///   - current: The follow-up each record has.
    ///   - draft: What was typed before Roster locked, if anything.
    init(_ ids: [String], current: [FollowUp?], resuming draft: FollowUpDraft? = nil) {
        self.ids = ids
        wasInterrupted = draft != nil
        let shared = Set(current.map { $0.map { [$0.on, $0.note ?? ""] } ?? [] })
        hadOne = shared.count == 1 && current.first.flatMap(\.self) != nil
        replaces = hadOne ? 0 : current.count { $0 != nil }
        if hadOne, let followUp = current.first.flatMap(\.self) {
            day = LinkDetails.typed(followUp.on)
            note = followUp.note ?? ""
        }
        start = self.draft
        if let draft { (day, note) = (draft.day, draft.note) }
    }

    convenience init(resuming draft: FollowUpDraft, current: [FollowUp?]) { self.init(draft.ids, current: current, resuming: draft) }

    var draft: FollowUpDraft { FollowUpDraft(ids: ids, day: day, note: note) }

    /// True once it's saved. Roster can lock before the sheet closes, and a draft of it would be saved twice.
    @ObservationIgnored var isSaved = false

    /// Whether locking keeps it.
    var isWorthKeeping: Bool { wasInterrupted || draft != start }

    /// Nil takes off the one they have.
    func followUp() throws(Logging.Complaint) -> FollowUp? {
        if hadOne, day.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        return FollowUp(on: try FollowUpDay.read(day), note: note)
    }

    func forget() {
        day = ""
        note = ""
        start = nil
    }
}

extension FollowUpEntry: Equatable {
    nonisolated static func == (a: FollowUpEntry, b: FollowUpEntry) -> Bool { a === b }
}
