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
            VStack(alignment: .leading, spacing: 1) {
                Text("\(link.label.text): \(link.other.name)")
                if let detail = link.other.detail { Text(detail).font(.caption) }
            }
            .foregroundStyle(.secondary)
            LinkFields(draft: $draft)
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
    /// For a new link, where the arrow keys choose how to link from inside the role. It only asks for what's quick to say.
    var keys: FinderField.Keys?
    @FocusState private var isFocused: Bool

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            if let keys {
                GridRow {
                    Text("Role")
                    FinderField(text: $draft.role, name: "Role", prompt: Self.rolePrompt, keys: keys)
                }
            } else {
                row("Role", $draft.role, Self.rolePrompt).focused($isFocused)
            }
            row("Started", $draft.started, "Optional date")
            row("Ended", $draft.ended, "Optional date")
            if keys == nil {
                row("Note", $draft.note, "Optional")
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    if draft.isOver {
                        Text("Past, because it ended.").foregroundStyle(.secondary)
                    } else {
                        KeyboardToggle("Current", isOn: $draft.isCurrent)
                    }
                }
            }
        }
        .onAppear { if keys == nil { isFocused = true } }
    }

    private static let rolePrompt = "Optional, like co-chair"

    private func row(_ title: String, _ text: Binding<String>, _ prompt: String) -> some View {
        GridRow {
            Text(title)
            NamedTextField(title, text: text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
        }
    }
}
