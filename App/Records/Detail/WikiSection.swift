import RosterKit
import SwiftUI

/// The open record's notes in Drew's wiki. Clicking one opens it in Obsidian.
struct WikiSection: View {
    let records: RecordsModel

    var body: some View {
        Section {
            if records.linkedNotes.isEmpty { Text("No linked notes yet.").foregroundStyle(.secondary) }
            ForEach(records.linkedNotes) { link in
                if records.isMissing(link) {
                    HStack(alignment: .firstTextBaseline) {
                        NoteLabel(link: link, isMissing: true)
                        Button("Relink…") { records.askToLinkNote(insteadOf: link) }.buttonStyle(.borderless).font(.callout)
                    }
                    .contextMenu { fixing(link) }
                } else {
                    Button { open(link) } label: { NoteLabel(link: link, isMissing: false) }
                        .buttonStyle(.plain)
                        .pointerStyle(.link)
                        .contextMenu {
                            Button("Open in Obsidian") { open(link) }
                            fixing(link)
                        }
                }
            }
            if !records.linkedNotes.isEmpty, records.missingNotes == nil, !records.isCheckingNotes {
                Text(records.wiki?.isChosen == true ? "Roster can’t find your vault right now." : "Choose your vault in Roster → Settings → Obsidian to open these.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text("Wiki")
                Spacer()
                Button("Link Note", systemImage: "plus") { records.askToLinkNote() }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        }
    }

    private func open(_ link: LinkedNote) { Task { await records.open(link) } }

    @ViewBuilder private func fixing(_ link: LinkedNote) -> some View {
        Button("Relink…") { records.askToLinkNote(insteadOf: link) }
        Button("Remove Link") { records.remove(link) }
    }
}

/// A note's title and folder.
struct NoteLabel: View {
    let link: LinkedNote
    let isMissing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isMissing ? "exclamationmark.triangle" : "doc.text")
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(link.note.title)
                if isMissing {
                    Text("Can’t find this note").font(.caption).foregroundStyle(.red)
                } else if let folder = link.note.folder {
                    Text(folder).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
