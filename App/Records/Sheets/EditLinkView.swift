import RosterKit
import SwiftUI

struct EditLinkView: View {
    let records: RecordsModel
    let link: RecordLink
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LinkDraft
    @State private var complaint: String?

    init(records: RecordsModel, link: RecordLink) {
        self.records = records
        self.link = link
        _draft = State(initialValue: LinkDraft(link.details))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Link").font(.headline)
            Text("\(link.label.text): \(link.other.name)").foregroundStyle(.secondary)
            LinkFields(draft: $draft, isNew: false)
            if let complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    complaint = records.updateLink(link.id, to: draft)
                    if complaint == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onChange(of: draft) { complaint = nil }
    }
}

/// The details of a link. The cursor starts in the role.
struct LinkFields: View {
    @Binding var draft: LinkDraft
    /// A new link only asks for what's quick to say.
    let isNew: Bool
    @FocusState private var isFocused: Bool

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            row("Role", $draft.role, "Optional, like co-chair").focused($isFocused)
            row("Started", $draft.started, "Optional date")
            row("Ended", $draft.ended, "Optional date")
            if !isNew {
                row("Note", $draft.note, "Optional")
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    Toggle("Current", isOn: $draft.isCurrent)
                }
            }
        }
        .onAppear { if !isNew { isFocused = true } }
    }

    private func row(_ title: String, _ text: Binding<String>, _ prompt: String) -> some View {
        GridRow {
            Text(title)
            TextField(title, text: text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
        }
    }
}
