import RosterKit
import SwiftUI

/// The table, or a message when there's nothing to put in it.
struct RecordListView: View {
    let records: RecordsModel

    var body: some View {
        VStack(spacing: 0) {
            FilterBar(records: records)
            Divider()
            RecordTable(records: records)
                .overlay {
                    // Not until the first rows have been read, or it would flash.
                    if records.rows.isEmpty, let section = records.rowsSection {
                        Group {
                            if records.hidesMatches { NoMatchesView(records: records) } else { EmptyListView(section: section, coldRule: records.coldRule) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                    }
                }
        }
    }
}

private extension RecordsModel {
    var coldRule: String { "People at \(coldLevel?.name ?? "a level") or above show up here after \(goingCold.days) days without contact." }
}

struct NoMatchesView: View {
    let records: RecordsModel

    var body: some View {
        ContentUnavailableView {
            Label("No matches", systemImage: "magnifyingglass")
        } description: {
            Text("Nothing in this list fits the search and filters.")
        } actions: {
            Button("Clear Filters") { records.clearFilters() }
        }
    }
}

struct EmptyListView: View {
    let section: RecordsModel.Section
    /// Who shows up in Going Cold.
    var coldRule = ""

    var body: some View {
        switch section {
        case .kind(let kind):
            ContentUnavailableView(
                "No \(kind.plural.lowercased()) yet", systemImage: kind.symbol, description: Text("Press ⌘N to add one, or ⌘K to find any record."))
        case .followUps:
            ContentUnavailableView(
                "Nothing to follow up on", systemImage: section.symbol,
                description: Text("Follow-ups that are overdue, or due in the next week, show up here. To add one, select a record and choose Set Follow-up… from the Records menu."))
        case .goingCold:
            ContentUnavailableView(
                "Nobody is going cold", systemImage: section.symbol,
                description: Text("\(coldRule) You can change that in Roster → Settings → Lists."))
        case .recent:
            ContentUnavailableView(
                "Nothing touched lately", systemImage: section.symbol,
                description: Text("Records that were changed or contacted in the last \(RecordsModel.recentDays) days show up here."))
        case .archive:
            ContentUnavailableView("The Archive is empty", systemImage: section.symbol)
        case .tag:
            ContentUnavailableView("No records have this tag", systemImage: section.symbol)
        case .spectrum:
            ContentUnavailableView(
                "Nobody here yet", systemImage: section.symbol,
                description: Text("People and orgs show up here once they have a stance on this issue or a link to it. Select one in its own list, then choose Set Stance… from the Records menu."))
        }
    }
}
