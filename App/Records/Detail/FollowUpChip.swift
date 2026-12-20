import RosterKit
import SwiftUI

/// When to follow up with the open record. It's red once that day has passed, and it says so too.
struct FollowUpChip: View {
    /// Both like `2026-12-19`.
    let day: String
    let today: String

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .foregroundStyle(isOverdue ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            .background(isOverdue ? AnyShapeStyle(.red.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.7)), in: .capsule)
    }

    private var isOverdue: Bool { day < today }

    private var text: String {
        if day == today { return "Follow up today" }
        let short = Timestamp.date(fromDay: day).map { ShortDay.text($0) } ?? day
        return isOverdue ? "Follow-up overdue: \(short)" : "Follow up \(short)"
    }
}
