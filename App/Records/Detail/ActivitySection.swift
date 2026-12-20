import RosterKit
import SwiftUI

/// What's logged about the open record. Clicking an entry shows its notes, and clicking a name opens that record.
struct ActivitySection: View {
    let records: RecordsModel
    let recordID: String
    @State private var isWhole = false

    /// More than this would make the column slow to open.
    private static let limit = 20

    var body: some View {
        Section {
            if records.activity.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
            ForEach(isWhole ? records.activity : Array(records.activity.prefix(Self.limit))) {
                EntryRow(records: records, entry: $0, others: $0.others(than: recordID))
            }
            if !isWhole, records.activity.count > Self.limit {
                Button("Show All \(records.activity.count.formatted())") { isWhole = true }.buttonStyle(.link)
            }
        } header: {
            HStack {
                Text("Activity")
                Spacer()
                Button("Log", systemImage: "plus") { records.askToLog() }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        }
    }
}

private struct EntryRow: View {
    let records: RecordsModel
    let entry: Interaction
    let others: [RecordMatch]
    @State private var isOpen = false
    @State private var showsEveryone = false

    private var limit: Int { showsEveryone ? others.count : isOpen ? 20 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { isOpen.toggle() } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.title).lineLimit(isOpen ? nil : 2)
                    Spacer(minLength: 8)
                    if let date = entry.date { Text(ShortDay.text(date)).font(.callout).foregroundStyle(.secondary) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Showing notes" : "")
            FlowLayout(spacing: 5) {
                Text(others.isEmpty ? entry.details.type.title : "\(entry.details.type.title) with").foregroundStyle(.secondary)
                ForEach(others.prefix(limit), id: \.id) { name($0) }
                if others.count > limit {
                    if isOpen {
                        Button("Show All \(others.count.formatted())") { showsEveryone = true }.buttonStyle(.link)
                    } else {
                        Text("and \((others.count - limit).formatted()) more").foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
            if isOpen { whole }
        }
        .contextMenu {
            Button("Edit Entry…") { records.askToEdit(entry) }
            Button("Delete Entry…") { records.askToDelete(entry) }
        }
    }

    private func name(_ record: RecordMatch) -> some View {
        Button { records.open(record.id) } label: {
            HStack(spacing: 4) {
                Text(record.name).lineLimit(1)
                if let detail = others.detail(of: record) { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
        .buttonStyle(.link)
    }

    @ViewBuilder private var whole: some View {
        if let date = entry.date {
            Text(date.formatted(date: .complete, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        if entry.details.body.isEmpty {
            Text("No notes.").font(.callout).foregroundStyle(.secondary)
        } else {
            Text(entry.details.body).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
        }
    }
}
