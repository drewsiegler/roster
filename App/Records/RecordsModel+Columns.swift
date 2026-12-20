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
        // It has no table.
        case .spectrum: return [.name]
        }
    }

    private var columns: [RecordField] {
        switch self {
        case .kind(let kind): RecordField.fields(for: kind)
        case .followUps: shownAtFirst + [.engagement, .tags, .email, .phone, .createdAt]
        case .goingCold: shownAtFirst + [.followUpNote, .tags, .pronouns, .createdAt]
        case .recent: shownAtFirst + [.engagement, .followUpOn, .email, .phone, .createdAt]
        case .spectrum: shownAtFirst
        case .archive, .tag: shownAtFirst + [.engagement, .lastContact, .followUpOn, .email, .phone, .createdAt]
        }
    }

    static let stanceWidth = 130.0

    private var sortAtFirst: RecordSort {
        switch self {
        case .followUps: RecordSort(field: .followUpOn)
        // Whoever has waited longest is first.
        case .goingCold: RecordSort(field: .lastContact)
        case .recent: RecordSort(field: .touchedAt, ascending: false)
        case .kind, .archive, .tag, .spectrum: RecordSort()
        }
    }

    /// Drew's layout, made to fit the columns there are now. Columns that were added later go last, hidden.
    ///
    /// - Parameters:
    ///   - saved: Nil for the layout the list starts with.
    ///   - fields: The columns Drew added. Only the list of their own kind has them.
    ///   - issues: Every issue. People and orgs can have a column for each, but only the ones that show are in the layout.
    func layout(saved: TableLayout?, fields: [CustomField] = [], issues: [RecordMatch] = []) -> TableLayout {
        var all = columns.map { TableLayout.Column(id: .field($0), width: $0.columnWidth, isVisible: saved == nil && shownAtFirst.contains($0)) }
        if case .kind(let kind) = self {
            all += fields.filter { $0.kind == kind }.map { .init(id: .custom($0.id), width: $0.type.columnWidth, isVisible: false) }
            if kind.hasStances {
                let shown = Set(saved?.columns.filter(\.isVisible).map(\.id) ?? [])
                all += issues.map { .init(id: .stance($0.id), width: Self.stanceWidth, isVisible: false) }.filter { shown.contains($0.id) }
            }
        }
        var left = all
        var layout = TableLayout(columns: [], sort: saved?.sort ?? sortAtFirst)
        for var column in saved?.columns ?? [] {
            guard let index = left.firstIndex(where: { $0.id == column.id }) else { continue }
            column.width = min(max(column.width, 50), 2000)
            // A list without names would be unreadable.
            if left.remove(at: index).id == .field(.name) { column.isVisible = true }
            layout.columns.append(column)
        }
        layout.columns += left
        if !all.contains(where: { $0.id == layout.sort.column }) { layout.sort = sortAtFirst }
        return layout
    }
}

/// Shorter for Roster's own fields.
extension RecordsModel {
    func setColumn(_ field: RecordField, isVisible: Bool) { setColumn(.field(field), isVisible: isVisible) }
    func text(of field: RecordField, in record: Record) -> String { text(of: .field(field), in: record) }
    func type(_ text: String, in field: RecordField, of id: String) { type(text, in: .field(field), of: id) }
    func discardDraft(of field: RecordField, in id: String) { discardDraft(of: .field(field), in: id) }
}
