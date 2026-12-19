import RosterKit
import SwiftUI

/// The table, or a message when there's nothing to put in it.
struct RecordListView: View {
    let records: RecordsModel

    var body: some View {
        RecordTable(records: records)
            .overlay {
                // Not until the first rows have been read, or it would flash.
                if records.rows.isEmpty, let section = records.rowsSection {
                    EmptyListView(section: section)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                }
            }
    }
}

struct EmptyListView: View {
    let section: RecordsModel.Section

    var body: some View {
        switch section {
        case .kind(let kind):
            ContentUnavailableView(
                "No \(kind.plural.lowercased()) yet", systemImage: kind.symbol, description: Text("Press ⌘N to add one."))
        case .archive:
            ContentUnavailableView("The Archive is empty", systemImage: "archivebox")
        case .tag:
            ContentUnavailableView("No records have this tag", systemImage: "tag")
        }
    }
}
