import RosterKit
import SwiftUI

/// One person or org. Clicking chooses it, and dragging it to another column records a stance.
struct SpectrumChip: View {
    let records: RecordsModel
    let board: SpectrumBoard
    let row: RecordRow
    /// Only for someone who shares a name with somebody else here.
    let secondLine: String?
    let stance: String
    let takeKeyboard: () -> Void
    @GestureState private var isPressed = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var isSelected: Bool { records.selection.contains(row.id) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: row.kind.symbol).imageScale(.small).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).lineLimit(2)
                if let secondLine { Text(secondLine).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.3)) : AnyShapeStyle(.background), in: .rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? AnyShapeStyle(.tint) : contrast == .increased ? AnyShapeStyle(.secondary) : AnyShapeStyle(.quaternary)) }
        .opacity(board.dragged.contains(row.id) ? 0.4 : 1)
        .contentShape(.rect)
        .gesture(clicks)
        .simultaneousGesture(drag)
        // If macOS takes the mouse away in the middle, `onEnded` never comes.
        .onChange(of: isPressed) { if !isPressed { board.stopDragging() } }
        .contextMenu { menu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(secondLine.map { "\(row.name), \($0)" } ?? row.name)
        .accessibilityValue(stance)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { click(.choose) }
        .accessibilityActions {
            ForEach(StanceLevel.menuOrder, id: \.self) { level in Button("Set stance to \(level.title)") { setStance(level) } }
        }
    }

    private var clicks: some Gesture {
        TapGesture().modifiers(.shift).onEnded { click(.extend) }
            .exclusively(before: TapGesture().modifiers(.command).onEnded { click(.toggle) })
            .exclusively(before: TapGesture().onEnded { click(.choose) })
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(SpectrumBoard.space))
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged {
                takeKeyboard()
                board.drag(row.id, to: $0.location)
            }
            .onEnded { _ in board.drop() }
    }

    private func click(_ click: SpectrumBoard.Click) {
        takeKeyboard()
        board.click(row.id, click)
    }

    @ViewBuilder private var menu: some View {
        ForEach(StanceLevel.menuOrder, id: \.self) { level in
            Button(level.title) { setStance(level) }
        }
        Divider()
        Button("Set Stance…") {
            board.include(row.id)
            records.askForStance()
        }
        Button("Log Interaction…") {
            board.include(row.id)
            records.askToLog()
        }
    }

    /// For everyone who's chosen, if this is one of them.
    private func setStance(_ level: StanceLevel) {
        board.include(row.id)
        if let issueID = records.spectrumIssueID { records.setStance(level, on: issueID, for: records.targets.map(\.id)) }
    }
}
