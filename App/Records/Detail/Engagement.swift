import RosterKit
import SwiftUI

/// Opposing levels have their own color, and the level's name is always there too.
struct EngagementChip: View {
    let level: EngagementLevel

    var body: some View {
        Text(level.name)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: .capsule)
            .accessibilityLabel("Engagement: \(level.name)" + (level.isAdversarial ? ", adversarial" : ""))
    }

    private var color: Color { level.isAdversarial ? .red : .blue }
}

struct EngagementPicker: View {
    /// From most opposed to most engaged.
    let levels: [EngagementLevel]
    let rank: Int?
    let onChange: (Int?) -> Void

    var body: some View {
        Picker("Engagement", selection: Binding { rank } set: { onChange($0) }) {
            Text("None").tag(Int?.none)
            ForEach(levels.filter { !$0.isAdversarial }) { Text($0.name).tag(Int?.some($0.rank)) }
            let adversarial = levels.filter(\.isAdversarial)
            if !adversarial.isEmpty {
                Section("Adversarial") {
                    // Mildest first, like the other ladder.
                    ForEach(adversarial.reversed()) { Text($0.name).tag(Int?.some($0.rank)) }
                }
            }
        }
    }
}
