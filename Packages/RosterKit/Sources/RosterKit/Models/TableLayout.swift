/// How Drew arranged a list's columns, and what it's sorted by.
public struct TableLayout: Codable, Equatable, Sendable {
    public struct Column: Codable, Equatable, Sendable {
        public var id: ColumnID
        public var width: Double
        public var isVisible: Bool

        public init(id: ColumnID, width: Double, isVisible: Bool) {
            self.id = id
            self.width = width
            self.isVisible = isVisible
        }
    }

    /// From left to right.
    public var columns: [Column]
    public var sort: RecordSort

    public init(columns: [Column], sort: RecordSort = RecordSort()) {
        self.columns = columns
        self.sort = sort
    }

    /// Leaves out what it can't read, like a column that a newer Roster added.
    public init(from decoder: any Decoder) throws {
        struct Readable<Value: Decodable>: Decodable {
            let value: Value?
            init(from decoder: any Decoder) { value = try? Value(from: decoder) }
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        columns = try container.decode([Readable<Column>].self, forKey: .columns).compactMap(\.value)
        sort = try container.decodeIfPresent(Readable<RecordSort>.self, forKey: .sort)?.value ?? RecordSort()
    }
}
