import RosterKit

/// Sorting from the View menu, which does what clicking a heading does. It's a sheet and not a submenu, because Drew's own
/// columns can have private names, and the menu bar can't be hidden from a screen share.
extension RecordsModel {
    /// The Spectrum isn't a list.
    var canSort: Bool { !isClosed && spectrumIssueID == nil }

    /// What the list can be sorted by: the columns that show, in their order.
    var sortColumns: [(value: ColumnID, name: String)] { layout.columns.filter(\.isVisible).map { ($0.id, title(of: $0.id)) } }

    func askToSort() {
        guard canSort else { return }
        // The order would change under whatever is being typed.
        saveDrafts()
        sheet = .sort
    }

    func sort(by column: ColumnID, ascending: Bool) {
        guard canSort, sortColumns.contains(where: { $0.value == column }) else { return }
        sort = RecordSort(column: column, ascending: ascending)
    }
}
