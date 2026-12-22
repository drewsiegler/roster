import RosterKit
import SwiftUI

/// Chooses which column the list is sorted by, and which way.
struct SortView: View {
    let records: RecordsModel
    @State private var chosen: ColumnID
    @State private var ascending: Bool
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    init(records: RecordsModel) {
        self.records = records
        _chosen = State(initialValue: records.sort.column)
        _ascending = State(initialValue: records.sort.ascending)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sort the List").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                GridRow {
                    Text("Sort by")
                    KeyboardPicker(title: "Column", selection: column, choices: records.sortColumns).focused($isFocused)
                }
                GridRow {
                    Text("Order")
                    KeyboardPicker(title: "Order", selection: $ascending, choices: [(true, "Ascending"), (false, "Descending")])
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sort") {
                    records.sort(by: column.wrappedValue, ascending: ascending)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear { isFocused = true }
    }

    /// Settings can delete or hide the chosen column while this is open. Names always show.
    private var column: Binding<ColumnID> {
        Binding { records.sortColumns.contains { $0.value == chosen } ? chosen : .field(.name) } set: { chosen = $0 }
    }
}
