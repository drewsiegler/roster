/// Links added, taken away or edited.
public struct LinkChange: UndoableChange {
    /// A row of the `link` table.
    struct Link: Hashable, Sendable {
        var id: String
        var fromID: String
        var typeID: String
        var toID: String
        var details: LinkDetails
        var createdAt: String
    }

    public static let none = LinkChange()

    var adding: [Link] = []
    var removing: [Link] = []
    /// Links as they should be afterward.
    var editing: [Link] = []

    public var isEmpty: Bool { adding.isEmpty && removing.isEmpty && editing.isEmpty }
    public var recordIDs: Set<String> { Set((adding + removing + editing).flatMap { [$0.fromID, $0.toID] }) }

    public func applied(to database: AppDatabase) throws -> LinkChange { try LinkRepository(database).apply(self) }
}
