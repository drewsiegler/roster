import RosterKit
import SwiftUI

/// When to follow up with the open record. It's red once that day has passed, and it says so too.
struct FollowUpChip: View {
    /// Both like `2026-12-19`.
    let day: String
    let today: String

    var body: some View {
        Text(text).chip(isOverdue ? .red : nil)
    }

    var isOverdue: Bool { day < today }

    private var text: String {
        if day == today { return "Follow up today" }
        let short = Timestamp.date(fromDay: day).map { ShortDay.text($0) } ?? day
        return isOverdue ? "Follow-up overdue: \(short)" : "Follow up \(short)"
    }
}
