/// Records to make into one.
public struct Merge: Equatable, Sendable {
    /// A column where they don't agree.
    public struct Conflict: Identifiable, Equatable, Sendable {
        public var column: ColumnID
        /// What each of them has, by record ID. The ones with nothing there are left out.
        public var values: [String: String]

        public var id: ColumnID { column }
    }

    public static let limit = 10

    public var ids: [String]
    /// The one that stays. The others go to the Archive.
    public var kept: String
    /// The record to take a column from. The ones that aren't here come from the kept record, if it has anything there.
    public var choices: [ColumnID: String]

    public init(ids: [String], kept: String, choices: [ColumnID: String] = [:]) {
        self.ids = ids
        self.kept = kept
        self.choices = choices
    }
}

/// What merging some records would do.
public struct MergePreview: Equatable, Sendable {
    /// In the order of `Merge.ids`.
    public var records: [Record]
    /// In the order of the detail column.
    public var conflicts: [Merge.Conflict]
    /// How much the kept record gets from the others.
    public var links: Int, entries: Int, stances: Int, tags: Int
    /// Links from one of them to another, which go away.
    public var linksBetween: Int
}

public enum MergeError: Error, Equatable {
    case needsTwo
    case tooMany
    case differentKinds
    /// Records in the Archive have to be restored first.
    case archived
    /// One of them isn't there any more.
    case gone
}

extension Merge {
    /// One of the values in a conflict, and every record that has it, however it's written there.
    public struct Option: Equatable, Sendable {
        public var ids: [String]
        public var value: String
    }
}

extension MergePreview {
    /// The different values in a conflict, the kept record's first and then in the order of the records.
    public func options(for conflict: Merge.Conflict, kept: String) -> [Merge.Option] {
        var options: [(key: String, option: Merge.Option)] = []
        for id in [kept] + records.map(\.id).filter({ $0 != kept }) {
            guard let value = conflict.values[id] else { continue }
            let key = SameValue.key(value, of: conflict.column.field)
            if let index = options.firstIndex(where: { $0.key == key }) {
                options[index].option.ids.append(id)
            } else {
                options.append((key, Merge.Option(ids: [id], value: value)))
            }
        }
        return options.map(\.option)
    }
}
