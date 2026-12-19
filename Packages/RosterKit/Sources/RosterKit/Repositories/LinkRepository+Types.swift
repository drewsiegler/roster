import GRDB

/// Changing the link types themselves.
extension LinkRepository {
    /// Hidden types aren't offered for new links. The links that have them stay.
    public func setHidden(_ isHidden: Bool, type id: String) throws {
        try database.pool.write { try $0.execute(sql: "UPDATE linkType SET hidden = ? WHERE id = ?", arguments: [isHidden, id]) }
    }
}
