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
                            if records.hidesMatches {
                                NoMatchesView(records: records)
                            } else if section == .kind(.person) {
                                FirstPeopleView(records: records)
                            } else {
                                EmptyListView(section: section, coldRule: records.coldRule)
                            }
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
