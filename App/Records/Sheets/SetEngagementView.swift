import RosterKit
import SwiftUI

/// Chooses a level for the selected records.
struct SetEngagementView: View {
    let records: RecordsModel
    let ids: [String]
    let kind: RecordKind

    var body: some View {
        ChoiceView(
            title: ids.count == 1 ? "Set Engagement" : "Set Engagement for \(ids.count.formatted()) Records",
            options: [(value: 0, name: "None")] + levels(adversarial: false),
            // Mildest first, like the other ladder.
            heading: "Adversarial", more: levels(adversarial: true).reversed(), current: current
        ) { records.setEngagement($0 == 0 ? nil : $0, for: ids) }
    }

    private func levels(adversarial: Bool) -> [ChoiceView<Int>.Option] {
        (records.levels[kind] ?? []).filter { $0.isAdversarial == adversarial }.map { (value: $0.rank, name: $0.name) }
    }

    /// The level they have now, if they share one. 0 is no level, because a list can't select nil.
    private var current: Int? {
        let ranks = Set(records.targets.map { $0.engagementRank ?? 0 })
        return ranks.count == 1 ? ranks.first : nil
    }
}
