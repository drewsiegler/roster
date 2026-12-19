import Foundation
import RosterKit

/// What the Records menu and the table's context menu do.
extension RecordsModel {
    /// The records an action applies to: the selected rows that are showing, or the one record that's open.
    var targets: [RecordRow] {
        if let detail { return [detail.row] }
        guard selection.count > 1 else { return [] }
        return rows.filter { selection.contains($0.id) }
    }

    var canArchive: Bool { targets.contains { $0.archivedAt == nil } }
    var canRestore: Bool { targets.contains { $0.archivedAt != nil } }
    /// Nothing is deleted for good from anywhere else.
    var canDeleteForever: Bool { section == .archive && canRestore }

    /// The kind whose ladder fits every target. Nil if they don't share one.
    var ladder: RecordKind? {
        let kinds = Set(targets.map(\.kind))
        guard kinds.count == 1, let kind = kinds.first, levels[kind]?.isEmpty == false else { return nil }
        return kind
    }

    func askForTags() {
        let ids = targets.map(\.id)
        if !ids.isEmpty { sheet = .addTags(ids: ids) }
    }

    func askForEngagement() {
        if let ladder { sheet = .setEngagement(ids: targets.map(\.id), ladder) }
    }

    var canSetStatus: Bool { !targets.isEmpty && targets.allSatisfy { RecordField.fields(for: $0.kind).contains(.status) } }

    func askForStatus() {
        if canSetStatus { sheet = .setStatus(ids: targets.map(\.id)) }
    }

    /// Dates are only ever set for one record at a time.
    var canSetDates: Bool { detail.map { RecordField.fields(for: $0.kind).contains(.startsAt) } ?? false }

    func askForDates() {
        if canSetDates, let detail { sheet = .setDates(id: detail.id) }
    }

    /// - Parameters:
    ///   - starts: What Drew typed. Empty for no date.
    ///   - ends: The same.
    /// - Returns: What's wrong with the dates, or nil if they're saved.
    func setDates(starts: String, ends: String, of id: String) -> String? {
        guard let record = detail?.row, record.id == id else { return nil }
        let isDay = record.hasDaysOnly
        var changes: [(field: RecordField, value: String?)] = []
        for (field, text) in [(RecordField.startsAt, starts), (.endsAt, ends)] {
            let text = text.trimmingCharacters(in: .whitespaces)
            // Typed dates have no seconds, so an untouched one is left alone.
            if text == DateRow.date(record[field], isDay: isDay).map({ TypedDate.text($0, isDay: isDay) }) ?? "" { continue }
            guard !text.isEmpty else {
                changes.append((field, nil))
                continue
            }
            guard let date = TypedDate.date(text, isDay: isDay) else {
                return "Type \(isDay ? "a date" : "a date and a time") like \(TypedDate.text(DateRow.nextHour, isDay: isDay))."
            }
            changes.append((field, DateRow.text(date, isDay: isDay)))
        }
        for (field, value) in changes { edit(field, to: value, for: [id]) }
        return nil
    }

    func archiveTargets() {
        let ids = targets.filter { $0.archivedAt == nil }.map(\.id)
        guard !ids.isEmpty else { return }
        if query.scope == .active { selectRow(after: ids) }
        change("Archive") { try records.archive(ids) }
    }

    func restoreTargets() {
        let ids = targets.filter { $0.archivedAt != nil }.map(\.id)
        guard !ids.isEmpty else { return }
        if query.scope == .archivedOnly { selectRow(after: ids) }
        change("Restore") { try records.restore(ids) }
    }

    func askToDeleteForever() {
        guard canDeleteForever else { return }
        saveDrafts()
        let targets = targets
        attempt(Problem.reading) {
            let ids = targets.map(\.id)
            sheet = .deleteForever(ids: ids, name: targets.count == 1 ? targets[0].name : nil, try records.deletionSummary(for: ids))
        }
    }

    func deleteForever(_ ids: [String]) {
        selectRow(after: ids)
        changeForever { try records.deleteForever(ids) }
    }

    /// Moves on from rows that are about to go, so the keyboard keeps its place.
    private func selectRow(after ids: [String]) {
        let leaving = Set(ids)
        guard let last = rows.lastIndex(where: { leaving.contains($0.id) }) else { return selection.subtract(leaving) }
        let next = rows[last...].first { !leaving.contains($0.id) } ?? rows[..<last].last { !leaving.contains($0.id) }
        selection = next.map { [$0.id] } ?? []
    }
}
