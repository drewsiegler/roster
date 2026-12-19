import RosterKit
import SwiftUI

/// Asks what kind of record to add. Arrow keys choose, Return adds and Esc cancels.
struct KindPickerView: View {
    let records: RecordsModel
    @Environment(\.dismiss) private var dismiss
    @State private var kind: RecordKind? = .person
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Record").font(.headline)
            List(RecordKind.allCases, id: \.self, selection: $kind) { kind in
                Label(kind.singular, systemImage: kind.symbol)
            }
            .listStyle(.bordered)
            .frame(height: 180)
            .focused($isFocused)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add", action: add).keyboardShortcut(.defaultAction).disabled(kind == nil)
            }
        }
        .padding(20)
        .frame(width: 280)
        .onAppear { isFocused = true }
    }

    private func add() {
        dismiss()
        records.newRecord(kind)
    }
}
