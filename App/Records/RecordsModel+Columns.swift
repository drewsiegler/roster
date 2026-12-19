import RosterKit

extension RecordsModel.Section {
    /// The columns a list starts with. The Archive and tags mix kinds, so they show only what most kinds share.
    var columns: [RecordField] {
        switch self {
        case .kind(let kind):
            let hidden = RecordField.hiddenAtFirst(for: kind)
            return RecordField.fields(for: kind).filter { !hidden.contains($0) }
        case .archive: return [.name, .kind, .category, .tags, .updatedAt, .archivedAt]
        case .tag: return [.name, .kind, .category, .tags, .updatedAt]
        }
    }
}
