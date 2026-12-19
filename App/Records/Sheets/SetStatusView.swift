import RosterKit
import SwiftUI

/// Chooses a status for the selected campaigns.
struct SetStatusView: View {
    let records: RecordsModel
    let ids: [String]

    var body: some View {
        ChoiceView(
            title: ids.count == 1 ? "Set Status" : "Set Status for \(ids.count.formatted()) Records",
            options: [(value: "", name: "None")] + RecordField.statuses.map { (value: $0, name: $0.capitalized) },
            current: current
        ) { records.edit(.status, to: $0.isEmpty ? nil : $0, for: ids) }
    }

    /// The status they have now, if they share one. Empty is no status, because a list can't select nil.
    private var current: String? {
        let statuses = Set(records.targets.map { $0.status ?? "" })
        return statuses.count == 1 ? statuses.first : nil
    }
}
