import RosterKit
import SwiftUI

/// Where the open record stands on each issue. Clicking an issue shows the history, and clicking a stance changes it.
struct StancesSection: View {
    let records: RecordsModel

    var body: some View {
        Section {
            if records.stances.isEmpty { Text("No stances yet.").foregroundStyle(.secondary) }
            ForEach(groups, id: \.issue.id) { StanceRow(records: records, issue: $0.issue, history: $0.history) }
        } header: {
            HStack {
                Text("Stances")
                Spacer()
                Button("Stance", systemImage: "plus") { records.askForStance() }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        }
    }

    /// In name order.
    private var groups: [(issue: RecordMatch, history: [Stance])] {
        let byIssue = Dictionary(grouping: records.stances, by: \.issue.id)
        return byIssue.values.map { ($0[0].issue, $0) }
            .sorted { ($0.issue.name, $0.issue.id).0.localizedStandardCompare($1.issue.name) == .orderedAscending }
    }
}

private struct StanceRow: View {
    let records: RecordsModel
    let issue: RecordMatch
    /// Newest first. There's always at least one.
    let history: [Stance]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: isOpen ? 2 : 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button { isOpen.toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                        Text(issue.name).lineLimit(isOpen ? nil : 2)
                        if issue.isArchived { Text("Archived").font(.caption).foregroundStyle(.secondary) }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(issue.isArchived ? "\(issue.name), archived" : issue.name)
                .accessibilityValue(isOpen ? "Showing history" : "")
                picker
            }
            Group {
                // No space between the lines, or a right-click there would do nothing.
                if isOpen { VStack(spacing: 0) { ForEach(history) { line($0) } } } else { caption }
            }
            .padding(.leading, 18)
        }
        .contextMenu {
            Button("Set Stance…") { records.askForStance(on: issue.id) }
            Button("Open Issue") { records.open(issue.id) }
        }
    }

    /// A pop-up like the one for engagement. Choosing another stance records it for today.
    private var picker: some View {
        HStack(spacing: 5) {
            Circle().fill(history[0].level.color).frame(width: 8, height: 8).accessibilityHidden(true)
            Picker("Stance on \(issue.name)", selection: Binding { history[0].level } set: {
                records.setStance($0, on: issue.id, for: [history[0].recordID])
            }) {
                ForEach(StanceLevel.menuOrder, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private var caption: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let date = history[0].date { Text(ShortDay.text(date)) }
            if let note = history[0].note { Text(note).lineLimit(1) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func line(_ stance: Stance) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Text(stance.level.title).font(.callout)
                Spacer(minLength: 8)
                if let date = stance.date { Text(ShortDay.text(date)).font(.callout).foregroundStyle(.secondary) }
            }
            if let note = stance.note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .contentShape(.rect)
        .contextMenu { Button("Delete from History…") { records.askToDelete(stance) } }
    }
}
