import GRDB

/// When to get back to someone, and about what.
public struct FollowUp: Codable, Hashable, Sendable {
    /// A day, like `2026-12-19`.
    public var on: String
    public var note: String?

    public init(on: String, note: String? = nil) {
        self.on = on
        self.note = note
    }
}

/// Follow-ups set, moved or cleared. Undoing it leaves alone any that changed again since.
public struct FollowUpChange: UndoableChange {
    /// The two columns, either of which can be empty.
    struct Value: Hashable, Sendable {
        var on: String?
        var note: String?
    }

    struct Step: Hashable, Sendable {
        var from: Value
        var to: Value
    }

    /// By record ID.
    var steps: [String: Step] = [:]

    public var isEmpty: Bool { steps.isEmpty }
    public var recordIDs: Set<String> { Set(steps.keys) }

    public func applied(to database: AppDatabase) throws -> FollowUpChange { try RecordRepository(database).apply(self) }
}
