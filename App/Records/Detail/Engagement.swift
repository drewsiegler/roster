import RosterKit
import SwiftUI

/// Opposing levels have their own color, and with Differentiate Without Color on, the chip says so too.
struct EngagementChip: View {
    let level: EngagementLevel
    @Environment(\.accessibilityDifferentiateWithoutColor) private var isWithoutColor

    var body: some View {
        Text(isWithoutColor && level.isAdversarial ? "\(level.name) (adversarial)" : level.name)
            .chip(level.isAdversarial ? .red : .blue)
            .accessibilityLabel("Engagement: \(level.name)" + (level.isAdversarial ? ", adversarial" : ""))
    }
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
