import CoreGraphics
import Observation
import RosterKit

/// What the mouse and the arrow keys do in a Spectrum. It only has IDs, never names.
@MainActor
@Observable
final class SpectrumBoard {
    enum Click { case choose, toggle, extend }
    enum Move { case up, down, left, right }

    /// Everything here measures from this view's corner.
    nonisolated static let space = "spectrum"
    static let chipWidth: CGFloat = 130, gap: CGFloat = 4

    /// Who is being dragged. Dragging stays inside Roster's window: macOS's own drag and drop would put names where other
    /// apps can read them.
    private(set) var dragged: Set<String> = []
    private(set) var dragPoint = CGPoint.zero
    /// The column they would land in. Nil where letting go does nothing.
    private(set) var target: StanceLevel?
    /// Where the arrow keys go on from.
    private var cursor: String?
    /// Who to scroll to: whoever was chosen last, here or by ⌘K, a link or Back.
    var inSight: String? {
        let chosen = records.selection
        return chosen == chosenHere ? cursor : chosen.count == 1 ? chosen.first : nil
    }

    /// Where the columns are, and the part of the window they can be seen in.
    @ObservationIgnored var frames: [StanceLevel: CGRect] = [:]
    @ObservationIgnored var area = CGRect.zero
    @ObservationIgnored var trayWidth: CGFloat = 0
    /// Where ⇧ extends from.
    @ObservationIgnored private var anchor: String?
    /// What the mouse and the arrow keys chose. If something else is chosen now, `cursor` and `anchor` are out of date.
    @ObservationIgnored private var chosenHere: Set<String> = []
    /// The column the cursor was in last, to go back to from Unknown.
    @ObservationIgnored private var lastLevel: StanceLevel?
    /// Esc was pressed, so nothing happens until the mouse button is up.
    @ObservationIgnored private var isCancelled = false
    @ObservationIgnored private let records: RecordsModel

    init(_ records: RecordsModel) { self.records = records }

    /// Everyone by where they stand, in name order. Nil is Unknown.
    var groups: [StanceLevel?: [RecordRow]] {
        // Until its own rows arrive, the model still has the last list's.
        records.rowsSection == records.section ? Dictionary(grouping: records.rows, by: \.stance) : [:]
    }

    // MARK: The mouse

    func click(_ id: String, _ click: Click) {
        switch click {
        case .choose: choose(id)
        case .toggle:
            choose(records.selection.symmetricDifference([id]), cursor: id, anchor: id)
        case .extend: extend(to: id)
        }
    }

    /// Chooses only this one, unless it's one of several that are chosen already.
    func include(_ id: String) {
        if !records.selection.contains(id) { choose(id) }
    }

    func drag(_ id: String, to point: CGPoint) {
        guard !isCancelled, !records.isClosed else { return }
        if dragged.isEmpty {
            include(id)
            dragged = records.selection.intersection(records.rows.map(\.id))
        }
        dragPoint = point
        let level = area.contains(point) ? frames.first { $0.value.contains(point) }?.key : nil
        // Nobody would move if they're all there already.
        let isNews = level.map { level in records.rows.contains { dragged.contains($0.id) && $0.stance != level } } ?? false
        let target = isNews ? level : nil
        if target != self.target { self.target = target }
    }

    func drop() {
        if let target, let issueID = records.spectrumIssueID, !dragged.isEmpty { records.setStance(target, on: issueID, for: Array(dragged)) }
        stopDragging()
    }

    /// The mouse button is up, or macOS took the mouse away.
    func stopDragging() {
        isCancelled = false
        letGo()
    }

    /// - Returns: False if nothing was being dragged.
    func cancelDrag() -> Bool {
        guard !dragged.isEmpty else { return false }
        isCancelled = true
        letGo()
        return true
    }

    private func letGo() {
        guard !dragged.isEmpty else { return }
        dragged = []
        target = nil
    }

    // MARK: The keyboard

    func move(_ move: Move, isExtending: Bool) {
        let groups = groups
        let columns = StanceLevel.allCases.filter { groups[$0] != nil }
        guard let start = place(in: groups) else {
            // Nothing is chosen yet, so any arrow starts at the beginning.
            if let first = columns.first.map({ groups[$0]![0] }) ?? groups[nil]?.first { choose(first.id) }
            return
        }
        let group = groups[start.level]!
        if isExtending {
            let step = start.level == nil ? trayStep(move) : move == .up ? -1 : move == .down ? 1 : 0
            let next = min(max(start.index + step, 0), group.count - 1)
            if next != start.index { extend(to: group[next].id) }
            return
        }
        guard let level = start.level else {
            let next = start.index + trayStep(move)
            if group.indices.contains(next) {
                choose(group[next].id)
            } else if move == .up, let back = lastLevel.flatMap({ groups[$0] }) ?? columns.first.flatMap({ groups[$0] }) {
                choose(back.last!.id)
            }
            return
        }
        lastLevel = level
        switch move {
        case .up: if start.index > 0 { choose(group[start.index - 1].id) }
        case .down:
            if start.index + 1 < group.count { choose(group[start.index + 1].id) } else if let first = groups[nil]?.first { choose(first.id) }
        case .left, .right:
            // Skips the empty ones.
            let index = columns.firstIndex(of: level)! + (move == .left ? -1 : 1)
            guard columns.indices.contains(index), let next = groups[columns[index]] else { return }
            choose(next[min(start.index, next.count - 1)].id)
        }
    }

    func chooseEveryone() { choose(Set(groups.values.joined().map(\.id)), cursor: cursor, anchor: anchor) }

    /// How far a move goes in Unknown, where the chips are in rows.
    private func trayStep(_ move: Move) -> Int {
        let perRow = max(1, Int((trayWidth + Self.gap) / (Self.chipWidth + Self.gap)))
        return switch move {
        case .up: -perRow
        case .down: perRow
        case .left: -1
        case .right: 1
        }
    }

    // MARK: Helpers

    private func choose(_ id: String) { choose([id], cursor: id, anchor: id) }

    private func choose(_ ids: Set<String>, cursor: String?, anchor: String?) {
        (chosenHere, self.cursor, self.anchor) = (ids, cursor, anchor)
        records.selection = ids
    }

    /// Chooses everyone from where ⇧ started. Between columns there's no order, so there it starts again.
    private func extend(to id: String) {
        let groups = groups
        if records.selection != chosenHere { anchor = place(in: groups).map { groups[$0.level]![$0.index].id } }
        let group = groups.values.first { $0.contains { $0.id == id } } ?? []
        guard let end = group.firstIndex(where: { $0.id == id }), let anchor, let start = group.firstIndex(where: { $0.id == anchor }) else { return choose(id) }
        choose(Set(group[min(start, end)...max(start, end)].map(\.id)), cursor: id, anchor: anchor)
    }

    /// Where the cursor is. If something else changed the selection, it's the first one that's chosen.
    private func place(in groups: [StanceLevel?: [RecordRow]]) -> (level: StanceLevel?, index: Int)? {
        func find(_ isIt: (RecordRow) -> Bool) -> (level: StanceLevel?, index: Int)? {
            for level in StanceLevel.allCases.map(Optional.some) + [nil] {
                if let index = groups[level]?.firstIndex(where: isIt) { return (level, index) }
            }
            return nil
        }
        if let cursor, records.selection.contains(cursor), let place = find({ $0.id == cursor }) { return place }
        return find { records.selection.contains($0.id) }
    }
}
