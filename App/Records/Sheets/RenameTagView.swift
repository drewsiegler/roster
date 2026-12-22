import RosterKit
import SwiftUI

struct RenameTagView: View {
    let records: RecordsModel
    let tag: Tag
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var complaint: String?
    @FocusState private var isFocused: Bool

    init(records: RecordsModel, tag: Tag) {
        self.records = records
        self.tag = tag
        _name = State(initialValue: tag.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Tag").font(.headline)
            NamedTextField("Name", text: $name)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
                .onChange(of: name) { complaint = nil }
            if let complaint { Text(complaint).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename", action: rename).keyboardShortcut(.defaultAction).disabled(Tag.names(in: name).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 320)
        .onAppear { isFocused = true }
    }

    private func rename() {
        complaint = records.renameTag(tag.id, to: name)
        if complaint == nil { dismiss() }
    }
}
