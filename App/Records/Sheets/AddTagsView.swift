import RosterKit
import SwiftUI

/// Adds tags to the selected records. The tags they have already stay.
struct AddTagsView: View {
    let records: RecordsModel
    let ids: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var names = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ids.count == 1 ? "Add Tags" : "Add Tags to \(ids.count.formatted()) Records").font(.headline)
            TagField(text: $names, suggestions: records.tags.map(\.tag.name), startsEditing: true, onSave: {}, onReturn: add) {
                dismiss()
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add", action: add).keyboardShortcut(.defaultAction).disabled(Tag.names(in: names).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func add() {
        dismiss()
        records.addTags(names, to: ids)
    }
}
