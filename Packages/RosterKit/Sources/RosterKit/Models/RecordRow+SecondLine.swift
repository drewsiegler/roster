extension RecordRow {
    /// Tells apart records with the same name, like `RecordMatch.detail`.
    var secondLine: String? { email ?? category ?? (tags.isEmpty ? phone : tags.map(\.name).joined(separator: ", ")) }
}

extension Array<RecordRow> {
    /// By record ID, for the ones that share a name and have something to tell them apart. Nobody else needs a second line.
    public var secondLines: [String: String] {
        let same = Dictionary(grouping: self) { $0.name.readsAs }.values.filter { $0.count > 1 }.joined()
        return Dictionary(uniqueKeysWithValues: same.compactMap { row in row.secondLine.map { (row.id, $0) } })
    }
}
