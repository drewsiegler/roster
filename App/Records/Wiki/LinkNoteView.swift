import RosterKit
import SwiftUI

/// Finds a note in the vault by name, for a new link or for one whose note was renamed.
struct LinkNoteView: View {
    let records: RecordsModel
    @Bindable var linking: NoteLinking
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(linking.isRelinking ? "Relink Note" : "Link Note").font(.headline)
                if let old = linking.old {
                    Text("Choose the note that used to be “\(old.note.title)”.").font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            switch linking.step {
            case .notAVault: ask(WikiVault.notAVault)
            case .noVault: ask("Choose your Obsidian vault’s folder first. Roster only reads the names of the notes in it.")
            case .unavailable: ask("Roster can’t find your vault. If it’s on another drive, connect it. If you moved it, choose it again.")
            case .reading, .ready: finder
            }
            HStack {
                if linking.step == .unavailable { Button("Try Again") { linking.read(records.wiki) } }
                if linking.step == .notAVault { Button("Use It Anyway") { records.useAnyway(for: linking) } }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                switch linking.step {
                case .noVault, .notAVault, .unavailable:
                    Button("Choose Vault…") { Task { await records.chooseVault(for: linking) } }.keyboardShortcut(.defaultAction)
                case .reading, .ready:
                    Button(linking.isRelinking ? "Relink" : "Link") { records.finish(linking) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(linking.choice == nil)
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func ask(_ text: String) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
    }

    private var finder: some View {
        VStack(spacing: 10) {
            FinderField(text: $linking.text, name: "Note", prompt: "Part of a note’s name", fontSize: 15, keys: .init(
                onMove: linking.move, onReturn: { records.finish(linking) }, onCancel: { dismiss() }))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(linking.matches, id: \.self, content: row) }.padding(6)
                }
                .onChange(of: linking.choice) { if let choice = linking.choice { proxy.scrollTo(choice) } }
            }
            .overlay {
                if linking.matches.isEmpty {
                    Text(linking.step == .reading ? "Reading your vault…" : linking.text.isEmpty ? "No notes to link" : "No matches").foregroundStyle(.secondary)
                }
            }
            .listBox()
            .frame(height: 290)
        }
    }

    private func row(_ note: WikiNote) -> some View {
        let isChosen = note == linking.choice
        return Button {
            linking.choice = note
            records.finish(linking)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(note.title)
                if let folder = note.folder {
                    Text(folder).font(.caption).foregroundStyle(isChosen ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor).opacity(0.8)) : AnyShapeStyle(.secondary))
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .highlighted(isChosen)
        }
        .buttonStyle(.plain)
        .id(note)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
