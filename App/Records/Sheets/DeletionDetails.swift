import RosterKit
import SwiftUI

extension DeletionSummary {
    func question(name: String?) -> String {
        name.map { "Delete “\($0)” forever?" } ?? "Delete \(records.formatted()) records forever?"
    }

    /// What goes along, one line for each kind of thing.
    var lines: [String] {
        [(links, "link", "links"), (stances, "stance", "stances"), (customValues, "value in your columns", "values in your columns"), (wikiLinks, "linked note", "linked notes")]
            .filter { $0.0 > 0 }
            .map { "\($0.formatted()) \($0 == 1 ? $1 : $2)" }
    }
}

/// What "Delete Forever" takes along.
struct DeletionDetails: View {
    let summary: DeletionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !summary.lines.isEmpty {
                Text("This also deletes \(summary.lines.formatted(.list(type: .and))).")
            }
            if !summary.interactions.isEmpty {
                Text("These log entries go too, because nobody else was in them:")
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(summary.interactions.enumerated()), id: \.offset) { _, interaction in
                            Text("\(day(interaction)): \(interaction.summary)").frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(height: min(CGFloat(summary.interactions.count) * 22, 160))
            }
            Text("You can’t undo this. Backups made before now still have it, until newer ones replace them or you delete them.")
        }
    }

    private func day(_ interaction: DeletionSummary.Interaction) -> String {
        Timestamp.date(from: interaction.occurredAt)?.formatted(date: .abbreviated, time: .omitted) ?? interaction.occurredAt
    }
}
