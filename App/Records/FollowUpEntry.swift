import Foundation
import Observation
import RosterKit

/// What's typed in Set Follow-up…. `RecordsModel` calls `forget()` when the sheet closes.
@MainActor
@Observable
final class FollowUpEntry {
    let ids: [String]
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

    /// - Parameter current: The follow-up each record has.
    init(_ ids: [String], current: [FollowUp?]) {
        self.ids = ids
        let shared = Set(current.map { $0.map { [$0.on, $0.note ?? ""] } ?? [] })
        hadOne = shared.count == 1 && current.first.flatMap(\.self) != nil
        replaces = hadOne ? 0 : current.count { $0 != nil }
        if hadOne, let followUp = current.first.flatMap(\.self) {
            day = LinkDetails.typed(followUp.on)
            note = followUp.note ?? ""
        }
    }

    /// Nil takes off the one they have.
    func followUp() throws(Logging.Complaint) -> FollowUp? {
        if hadOne, day.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        return FollowUp(on: try FollowUpDay.read(day), note: note)
    }

    func forget() {
        day = ""
        note = ""
    }
}

extension FollowUpEntry: Equatable {
    nonisolated static func == (a: FollowUpEntry, b: FollowUpEntry) -> Bool { a === b }
}
