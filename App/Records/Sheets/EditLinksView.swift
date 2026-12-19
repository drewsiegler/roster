import RosterKit
import SwiftUI

/// The open record's links in a list, for editing and removing them without the mouse.
struct EditLinksView: View {
    let records: RecordsModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @FocusState private var isFocused: Bool

    /// How many removals ⌘Z can put back. Only the ones made here, because Drew can't see what else it would undo.
    @State private var removed = 0

    private var link: RecordLink? { records.links.first { $0.id == selected } }

    var body: some View {
        let names = LinkNames(records.links)
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Links").font(.headline)
            List(records.links, selection: $selected) { link in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(link.label.text): \(link.title)")
                        if let caption = link.caption(in: names) { Text(caption).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    if link.other.isArchived { Text("Archived").font(.caption).foregroundStyle(.secondary) }
                }
            }
            .listStyle(.bordered)
            .frame(height: 260)
            .focused($isFocused)
            .onDeleteCommand(perform: remove)
            Text("Return edits, Delete removes, ⌘Z puts it back, and ⌘O opens the other record.")
                .fixedSize(horizontal: false, vertical: true)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Remove", action: remove).disabled(link == nil)
                // This sheet has its own undo history, which is empty. The links are in the window's.
                Button("Undo") {
                    removed -= 1
                    records.undoManager?.undo()
                }
                .keyboardShortcut("z")
                .disabled(removed == 0)
                Button("Open") {
                    guard let link else { return }
                    dismiss()
                    records.open(link.other.id)
                }
                .keyboardShortcut("o")
                .disabled(link == nil)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Edit…") { if let link { records.sheet = .editLink(link) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(link == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            selected = records.links.first?.id
            isFocused = true
        }
    }

    /// Moves to the next link, so the keyboard keeps its place.
    private func remove() {
        guard let index = records.links.firstIndex(where: { $0.id == selected }) else { return }
        let count = records.links.count
        records.removeLinks([records.links[index].id])
        if records.links.count < count { removed += 1 }
        selected = records.links.isEmpty ? nil : records.links[min(index, records.links.count - 1)].id
        if selected == nil { dismiss() }
    }
}
