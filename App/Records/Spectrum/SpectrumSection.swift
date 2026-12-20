import RosterKit
import SwiftUI

/// How many people and orgs stand where on the open issue.
struct SpectrumSection: View {
    let records: RecordsModel

    var body: some View {
        Section("Spectrum") {
            ForEach(StanceLevel.menuOrder, id: \.self) { level in
                count(level.title, level) { Circle().fill(level.color) }
            }
            // Nobody has asked them yet, so there's no color.
            count("Unknown", nil) { Circle().strokeBorder(.secondary) }
            if records.spectrumIssueID != records.detail?.id {
                Button("Open Spectrum", action: records.openSpectrum)
            }
        }
    }

    private func count(_ title: String, _ level: StanceLevel?, dot: () -> some View) -> some View {
        LabeledContent {
            // Blank for the moment it takes to count them.
            Text(records.stanceCounts.map { ($0[level] ?? 0).formatted() } ?? "").monospacedDigit()
        } label: {
            HStack(spacing: 7) {
                dot().frame(width: 8, height: 8).accessibilityHidden(true)
                Text(title)
            }
        }
    }
}
