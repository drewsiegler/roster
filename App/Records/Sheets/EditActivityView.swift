import RosterKit
import SwiftUI

/// The open record's log in a list, for editing and deleting entries without the mouse.
struct EditActivityView: View {
    let records: RecordsModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @FocusState private var isFocused: Bool

    private var entry: Interaction? { records.activity.first { $0.id == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Activity").font(.headline)
            List(records.activity, selection: $selected) { entry in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.title).lineLimit(1)
                        Spacer(minLength: 8)
                        if let date = entry.date { Text(ShortDay.text(date)).font(.callout).foregroundStyle(.secondary) }
                    }
                    Text(caption(entry)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .listStyle(.bordered)
            .frame(height: 300)
            .focused($isFocused)
            .onDeleteCommand(perform: delete)
            Text("Return edits, and Delete asks before it deletes.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Delete…", action: delete).disabled(entry == nil)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Edit…") { if let entry { records.askToEdit(entry) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(entry == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            selected = records.activity.first?.id
            isFocused = true
        }
    }

    private func caption(_ entry: Interaction) -> String {
        let others = entry.others(than: records.detail?.id ?? "")
        return others.isEmpty ? entry.details.type.title : "\(entry.details.type.title) with \(others.shortList(limit: 4))"
    }

    private func delete() {
        if let entry { records.askToDelete(entry) }
    }
}
