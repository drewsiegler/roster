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
                            if records.hidesMatches { NoMatchesView(records: records) } else { EmptyListView(section: section) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                    }
                }
        }
    }
}

private struct NoMatchesView: View {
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

    var body: some View {
        switch section {
        case .kind(let kind):
            ContentUnavailableView(
                "No \(kind.plural.lowercased()) yet", systemImage: kind.symbol, description: Text("Press ⌘N to add one, or ⌘K to find any record."))
        case .followUps:
            ContentUnavailableView(
                "Nothing to follow up on", systemImage: "bell",
                description: Text("Follow-ups that are overdue, or due in the next week, show up here. To add one, select a record and choose Set Follow-up… from the Records menu."))
        case .archive:
            ContentUnavailableView("The Archive is empty", systemImage: "archivebox")
        case .tag:
            ContentUnavailableView("No records have this tag", systemImage: "tag")
        }
    }
}
