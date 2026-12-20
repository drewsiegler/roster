import RosterKit

extension RecordsModel.Section {
    /// The columns a list starts with. The Archive and tags mix kinds, so they show only what most kinds share.
    private var shownAtFirst: [RecordField] {
        switch self {
        case .kind(let kind):
            let hidden = RecordField.hiddenAtFirst(for: kind)
            return RecordField.fields(for: kind).filter { !hidden.contains($0) }
        case .followUps: return [.name, .kind, .followUpOn, .followUpNote, .lastContact]
        case .goingCold: return [.name, .engagement, .lastContact, .followUpOn, .email, .phone]
        case .recent: return [.name, .kind, .touchedAt, .lastContact, .tags]
        case .archive: return [.name, .kind, .category, .tags, .updatedAt, .archivedAt]
        case .tag: return [.name, .kind, .category, .tags, .updatedAt]
        }
    }

    private var columns: [RecordField] {
        switch self {
        case .kind(let kind): RecordField.fields(for: kind)
        case .followUps: shownAtFirst + [.engagement, .tags, .email, .phone, .createdAt]
        case .goingCold: shownAtFirst + [.followUpNote, .tags, .pronouns, .createdAt]
        case .recent: shownAtFirst + [.engagement, .followUpOn, .email, .phone, .createdAt]
        case .archive, .tag: shownAtFirst + [.engagement, .lastContact, .followUpOn, .email, .phone, .createdAt]
        }
    }

    private var sortAtFirst: RecordSort {
        switch self {
        case .followUps: RecordSort(field: .followUpOn)
        // Whoever has waited longest is first.
        case .goingCold: RecordSort(field: .lastContact)
        case .recent: RecordSort(field: .touchedAt, ascending: false)
        case .kind, .archive, .tag: RecordSort()
        }
    }

    /// Drew's layout, made to fit the columns there are now. Columns that were added later go last, hidden.
    ///
    /// - Parameter saved: Nil for the layout the list starts with.
    func layout(saved: TableLayout?) -> TableLayout {
        func column(_ field: RecordField) -> TableLayout.Column {
            .init(id: field.rawValue, width: field.columnWidth, isVisible: saved == nil && shownAtFirst.contains(field))
        }
        var left = columns
        var layout = TableLayout(columns: [], sort: saved?.sort ?? sortAtFirst)
        for var column in saved?.columns ?? [] {
            guard let index = left.firstIndex(where: { $0.rawValue == column.id }) else { continue }
            column.width = min(max(column.width, 50), 2000)
            // A list without names would be unreadable.
            if left.remove(at: index) == .name { column.isVisible = true }
            layout.columns.append(column)
        }
        layout.columns += left.map(column)
        if !columns.contains(layout.sort.field) { layout.sort = sortAtFirst }
        return layout
    }
}

extension TableLayout.Column {
    var field: RecordField? { RecordField(rawValue: id) }
}
