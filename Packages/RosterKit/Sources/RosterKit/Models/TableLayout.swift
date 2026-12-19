/// How Drew arranged a list's columns, and what it's sorted by.
public struct TableLayout: Codable, Equatable, Sendable {
    public struct Column: Codable, Equatable, Sendable {
        /// A `RecordField`'s raw value. Custom fields will add their own IDs.
        public var id: String
        public var width: Double
        public var isVisible: Bool

        public init(id: String, width: Double, isVisible: Bool) {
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
}
