import RosterKit
import SwiftUI

/// The five columns, and the Unknown tray under them.
struct SpectrumColumns: View {
    let records: RecordsModel
    let board: SpectrumBoard
    /// Puts the cursor in the Spectrum, so the arrow keys work after a click.
    let takeKeyboard: () -> Void

    private static let narrowest: CGFloat = 104

    var body: some View {
        let groups = board.groups, inSight = InSight(board.inSight, in: groups), secondLines = records.rowsSection == records.section ? records.rows.secondLines : [:]
        VStack(spacing: 8) {
            GeometryReader { geometry in
                ScrollViewReader { scroller in
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(StanceLevel.allCases, id: \.self) { level in
                                group(level, groups[level] ?? [], secondLines, inSight)
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SpectrumBoard.space)) } action: { board.frames[level] = $0 }
                                    .id(level)
                            }
                        }
                        .frame(width: max(geometry.size.width, Self.narrowest * 5 + 24), height: geometry.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .onChange(of: inSight, initial: true) { if let level = inSight?.level { scroller.scrollTo(level) } }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SpectrumBoard.space)) } action: { board.area = $0 }
            group(nil, groups[nil] ?? [], secondLines, inSight).frame(height: 150)
        }
        .padding(10)
    }

    private func group(_ level: StanceLevel?, _ rows: [RecordRow], _ secondLines: [String: String], _ inSight: InSight?) -> some View {
        SpectrumGroup(
            records: records, board: board, level: level, rows: rows, secondLines: secondLines,
            inSight: inSight?.level == level ? inSight?.id : nil, takeKeyboard: takeKeyboard)
    }

    /// Who to scroll to, and which column they're in.
    private struct InSight: Equatable {
        let id: String
        let level: StanceLevel?

        init?(_ id: String?, in groups: [StanceLevel?: [RecordRow]]) {
            guard let id, let group = groups.first(where: { $0.value.contains { $0.id == id } }) else { return nil }
            (self.id, level) = (id, group.key)
        }
    }
}

/// One column, or the Unknown tray.
private struct SpectrumGroup: View {
    let records: RecordsModel
    let board: SpectrumBoard
    /// Nil for Unknown.
    let level: StanceLevel?
    let rows: [RecordRow]
    let secondLines: [String: String]
    /// Who in here to scroll to.
    let inSight: String?
    let takeKeyboard: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    private var color: Color { level?.color ?? .secondary }
    private var isTarget: Bool { level != nil && board.target == level }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { scroller in
                ScrollView {
                    chips.padding(6)
                }
                .onChange(of: inSight, initial: true) { if let inSight { scroller.scrollTo(inSight) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(color.opacity(isTarget ? 0.28 : 0.08))
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(isTarget || contrast == .increased ? 1 : 0.3), lineWidth: isTarget ? 2 : 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title), \(rows.count)")
    }

    private var title: String { level?.title ?? "Unknown" }

    private var header: some View {
        HStack(spacing: 6) {
            Text(title).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(rows.count.formatted()).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(color.opacity(0.18))
        .overlay(alignment: .top) { color.frame(height: 3) }
        // The group around it says the same.
        .accessibilityHidden(true)
    }

    @ViewBuilder private var chips: some View {
        if level != nil {
            LazyVStack(spacing: SpectrumBoard.gap) { chipList }
        } else if rows.isEmpty {
            Text("People and orgs linked to this issue show up here until they have a stance.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: SpectrumBoard.chipWidth), spacing: SpectrumBoard.gap, alignment: .top)], spacing: SpectrumBoard.gap) { chipList }
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { board.trayWidth = $0 }
        }
    }

    private var chipList: some View {
        ForEach(rows) { row in
            SpectrumChip(
                records: records, board: board, row: row, secondLine: secondLines[row.id], stance: title, takeKeyboard: takeKeyboard)
        }
    }
}
