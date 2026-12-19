/// A change to the database that undoes another one. Applying it gives back its own opposite, for Redo.
public protocol UndoableChange: Equatable, Sendable {
    /// True if there's nothing to undo.
    var isEmpty: Bool { get }
    /// The records it changes.
    var recordIDs: Set<String> { get }

    func applied(to database: AppDatabase) throws -> Self
}
