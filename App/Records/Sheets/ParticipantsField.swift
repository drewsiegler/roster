import RosterKit
import SwiftUI

/// Who was there: a chip for each of them, then a field that finds more.
struct ParticipantsField: View {
    let records: RecordsModel
    let logging: Logging
    let mover: CursorMover
    let onCancel: () -> Void

    @State private var chipsHeight: CGFloat = 26

    /// Logging with hundreds of people selected shouldn't fill the sheet.
    private static let limit = 20

    var body: some View {
        @Bindable var search = logging.search
        VStack(alignment: .leading, spacing: 6) {
            if !logging.chips.isEmpty {
                ScrollView {
                    FlowLayout {
                        ForEach(logging.chips.prefix(Self.limit)) { chip in
                            ChipView(chip: chip, detail: logging.detail(of: chip)) { logging.remove(chip.id) }
                        }
                        if logging.chips.count > Self.limit {
                            Text("and \((logging.chips.count - Self.limit).formatted()) more").foregroundStyle(.secondary).padding(.vertical, 3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chipsHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                // About four lines. The rest scroll, so the sheet still fits on a laptop's screen.
                .frame(height: min(chipsHeight, 110))
            }
            FinderField(text: $search.text, name: "With", prompt: "Type a name", startsFocused: false, keys: .init(
                onMove: search.move,
                onReturn: { if let choice = search.choice { choose(choice) } else if search.text.isEmpty { mover.next() } },
                onCancel: { if search.text.isEmpty { onCancel() } else { search.text = "" } },
                onDelete: logging.removeLast))
            if !search.text.isEmpty { FinderResults(search: search, onChoose: choose).frame(height: 140) }
        }
    }

    private func choose(_ choice: RecordSearch.Choice) { records.add(choice, to: logging) }
}

private struct ChipView: View {
    let chip: Logging.Chip
    /// Only if another one has the same name.
    let detail: String?
    let onRemove: () -> Void

    private var isNew: Bool { if case .new = chip.id { true } else { false } }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: chip.kind.symbol).imageScale(.small).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(chip.name).lineLimit(1)
            if let detail { Text(detail).lineLimit(1).font(.caption).foregroundStyle(.secondary) }
            if isNew { Text("new").font(.caption).foregroundStyle(.secondary) }
            Button("Remove \(chip.name)", systemImage: "xmark", action: onRemove)
                .labelStyle(.iconOnly)
                .imageScale(.small)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.7), in: .capsule)
        .help(chip.detail ?? "")
    }
}
