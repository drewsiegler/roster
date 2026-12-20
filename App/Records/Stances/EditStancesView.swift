import RosterKit
import SwiftUI

/// All of the open record's stances in a list, for changing and deleting them without the mouse.
struct EditStancesView: View {
    let records: RecordsModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @FocusState private var isFocused: Bool

    private var stance: Stance? { records.stances.first { $0.id == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Stances").font(.headline)
            List(records.stances, selection: $selected) { stance in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline) {
                        // The stance first, because an issue's name can be long.
                        Text("\(stance.level.title) on \(stance.issue.name)").lineLimit(1)
                        Spacer(minLength: 8)
                        if let date = stance.date { Text(ShortDay.text(date)).font(.callout).foregroundStyle(.secondary) }
                    }
                    if let note = stance.note { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            .listStyle(.bordered)
            .frame(height: 300)
            .focused($isFocused)
            .onDeleteCommand(perform: delete)
            Text("Return sets a new stance on that issue, and Delete asks before it takes one out of the history.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Delete…", action: delete).disabled(stance == nil)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set Stance…") { if let stance { records.askForStance(on: stance.issue.id) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(stance == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            selected = records.stances.first?.id
            isFocused = true
        }
    }

    private func delete() {
        if let stance { records.askToDelete(stance) }
    }
}
