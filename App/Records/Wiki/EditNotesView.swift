import RosterKit
import SwiftUI

/// The open record's notes in a list, for opening, relinking and removing them without the mouse.
struct EditNotesView: View {
    let records: RecordsModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @FocusState private var isFocused: Bool
    /// How many removals ⌘Z can put back. Only the ones made here, because Drew can't see what else it would undo.
    @State private var removed = 0

    private var link: LinkedNote? { records.linkedNotes.first { $0.id == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Linked Notes").font(.headline)
            List(records.linkedNotes, selection: $selected) { NoteLabel(link: $0, isMissing: records.isMissing($0)) }
                .listStyle(.bordered)
                .frame(height: 220)
                .focused($isFocused)
                .onDeleteCommand(perform: remove)
            Text("Return opens the note in Obsidian, ⌘R relinks it, Delete removes the link, and ⌘Z puts it back. The note itself never changes.")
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
                Button("Relink…") { if let link { records.askToLinkNote(insteadOf: link) } }
                    .keyboardShortcut("r")
                    .disabled(link == nil)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open") { if let link { Task { await records.open(link) } } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(link.map(records.isMissing) ?? true)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            selected = records.linkedNotes.first?.id
            isFocused = true
        }
    }

    /// Moves to the next note, so the keyboard keeps its place.
    private func remove() {
        guard let index = records.linkedNotes.firstIndex(where: { $0.id == selected }) else { return }
        let count = records.linkedNotes.count
        records.remove(records.linkedNotes[index])
        if records.linkedNotes.count < count { removed += 1 }
        selected = records.linkedNotes.isEmpty ? nil : records.linkedNotes[min(index, records.linkedNotes.count - 1)].id
        if selected == nil { dismiss() }
    }
}
