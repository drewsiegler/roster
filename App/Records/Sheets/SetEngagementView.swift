import RosterKit
import SwiftUI

/// Chooses a level for the selected records. Arrow keys choose, Return sets it and Esc cancels.
struct SetEngagementView: View {
    let records: RecordsModel
    let ids: [String]
    let kind: RecordKind
    @Environment(\.dismiss) private var dismiss
    /// 0 is no level, because a list can't select nil.
    @State private var rank: Int?
    @FocusState private var isFocused: Bool

    init(records: RecordsModel, ids: [String], kind: RecordKind) {
        self.records = records
        self.ids = ids
        self.kind = kind
        // Starts on the level they have now, if they share one.
        let ranks = Set(records.targets.map(\.engagementRank))
        _rank = State(initialValue: ranks.count == 1 ? ranks.first! ?? 0 : nil)
    }

    var body: some View {
        let levels = records.levels[kind] ?? []
        let adversarial = levels.filter(\.isAdversarial)
        VStack(alignment: .leading, spacing: 12) {
            Text(ids.count == 1 ? "Set Engagement" : "Set Engagement for \(ids.count.formatted()) Records").font(.headline)
            List(selection: $rank) {
                Text("None").tag(0)
                ForEach(levels.filter { !$0.isAdversarial }) { Text($0.name).tag($0.rank) }
                if !adversarial.isEmpty {
                    Section("Adversarial") {
                        // Mildest first, like the other ladder.
                        ForEach(adversarial.reversed()) { Text($0.name).tag($0.rank) }
                    }
                }
            }
            .listStyle(.bordered)
            .frame(height: adversarial.isEmpty ? 170 : 320)
            .focused($isFocused)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set", action: set).keyboardShortcut(.defaultAction).disabled(rank == nil)
            }
        }
        .padding(20)
        .frame(width: 320)
        .onAppear { isFocused = true }
    }

    private func set() {
        guard let rank else { return }
        dismiss()
        records.setEngagement(rank == 0 ? nil : rank, for: ids)
    }
}
