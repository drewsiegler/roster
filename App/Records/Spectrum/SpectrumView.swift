import RosterKit
import SwiftUI

/// Where everyone stands on an issue, from Active opponent to Active ally, with whoever nobody has asked yet underneath.
struct SpectrumView: View {
    let records: RecordsModel
    @State private var board: SpectrumBoard
    @FocusState private var isFocused: Bool

    init(records: RecordsModel) {
        self.records = records
        _board = State(initialValue: SpectrumBoard(records))
    }

    var body: some View {
        VStack(spacing: 0) {
            heading
            FilterBar(records: records)
            Divider()
            SpectrumColumns(records: records, board: board, takeKeyboard: takeKeyboard)
                // Chosen chips go gray when the arrow keys are somewhere else, like rows in a table.
                .tint(isFocused ? .accentColor : .gray)
                // Only here. Around the search field too, this would take the arrows and Return while Drew types in it.
                .focusable(interactions: .edit)
                .focused($isFocused)
                // The chosen chips show it instead.
                .focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .escape], phases: [.down, .repeat], action: press)
                .onCommand(#selector(NSResponder.selectAll(_:)), perform: board.chooseEveryone)
                .overlay { message }
        }
        .coordinateSpace(.named(SpectrumBoard.space))
        .overlay(alignment: .topLeading) { DraggedChip(records: records, board: board) }
        .task { await placeCursor() }
        .onDisappear { board.stopDragging() }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Button("Back", systemImage: "chevron.left", action: records.goBack).disabled(records.history.back.isEmpty)
            if let issue = records.spectrumIssueID.flatMap(records.issue) {
                Text(issue.name).font(.title3.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
                if issue.isArchived { Text("Archived").font(.callout).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    @ViewBuilder private var message: some View {
        // Not until the first rows have been read, or it would flash.
        if records.rows.isEmpty, let section = records.rowsSection, section == records.section {
            Group {
                if records.hidesMatches { NoMatchesView(records: records) } else { EmptyListView(section: section) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
        }
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        let move: SpectrumBoard.Move
        switch press.key {
        case .upArrow: move = .up
        case .downArrow: move = .down
        case .leftArrow: move = .left
        case .rightArrow: move = .right
        case .escape: return board.cancelDrag() ? .handled : .ignored
        default:
            guard records.canSetStance else { return .ignored }
            records.askForStance()
            return .handled
        }
        // ⌘ and ⌥ with an arrow belong to the menus.
        guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
        board.move(move, isExtending: press.modifiers.contains(.shift))
        return .handled
    }

    private func takeKeyboard() { isFocused = true }

    /// A view that's just opening can drop the first request.
    private func placeCursor() async {
        for _ in 1...20 where !isFocused && !Task.isCancelled {
            isFocused = true
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

/// What's under the mouse while dragging.
private struct DraggedChip: View {
    let records: RecordsModel
    let board: SpectrumBoard

    var body: some View {
        if !board.dragged.isEmpty {
            Text(text)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: .rect(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint) }
                .shadow(radius: 5, y: 2)
                .fixedSize()
                .position(x: board.dragPoint.x, y: board.dragPoint.y - 16)
                .allowsHitTesting(false)
        }
    }

    private var text: String {
        board.dragged.count == 1 ? records.rows.first { board.dragged.contains($0.id) }?.name ?? "" : "\(board.dragged.count) records"
    }
}
