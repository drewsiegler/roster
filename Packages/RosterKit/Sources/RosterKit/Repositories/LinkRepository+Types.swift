import Foundation
import GRDB

/// A link type and how many links have it, past ones included.
public struct LinkTypeUse: Identifiable, Equatable, Sendable {
    public var type: LinkType
    public var count: Int
    public var id: String { type.id }

    /// Built-in types stay, because other parts of Roster need them.
    public var canDelete: Bool { !type.isBuiltIn && count == 0 }
}

/// Changing the link types themselves.
extension LinkRepository {
    /// Every type in order, hidden ones included, now and after every change.
    public func observeTypes() -> AsyncThrowingStream<[LinkTypeUse], any Error> {
        database.observe(["linkType", "link"]) { db in
            let counts = Dictionary(uniqueKeysWithValues: try Row
                .fetchAll(db, sql: "SELECT typeId, count(*) FROM link GROUP BY typeId").map { ($0[0] as String, $0[1] as Int) })
            return try Self.fetchTypes(db).map { LinkTypeUse(type: $0, count: counts[$0.id] ?? 0) }
        }
    }

    /// - Parameters:
    ///   - inverseName: How it reads from the other end. Ignored if it's symmetric.
    ///   - fromKinds: Nil for any kind.
    ///   - toKinds: The same. Ignored if it's symmetric.
    @discardableResult
    public func addType(
        name: String, inverseName: String, isSymmetric: Bool, fromKinds: Set<RecordKind>?, toKinds: Set<RecordKind>?
    ) throws -> LinkType {
        let id = UUID().uuidString
        return try database.pool.write { db in
            let names = try checked(name, inverseName, isSymmetric: isSymmetric, for: id, db)
            try db.execute(
                sql: """
                    INSERT INTO linkType (id, name, inverseName, symmetric, fromKinds, toKinds, sortOrder, builtIn, hidden)
                    SELECT ?, ?, ?, ?, ?, ?, ifnull(max(sortOrder), 0) + 1, 0, 0 FROM linkType
                    """,
                arguments: [id, names.name, names.inverse, isSymmetric, Self.text(fromKinds), Self.text(isSymmetric ? fromKinds : toKinds)])
            return try Self.type(id, db)!
        }
    }

    public func renameType(_ id: String, name: String, inverseName: String) throws {
        try database.pool.write { db in
            guard let type = try Self.type(id, db) else { return }
            let names = try checked(name, inverseName, isSymmetric: type.isSymmetric, for: id, db)
            try db.execute(sql: "UPDATE linkType SET name = ?, inverseName = ? WHERE id = ?", arguments: [names.name, names.inverse, id])
        }
    }

    /// Hidden types aren't offered for new links. The links that have them stay.
    public func setHidden(_ isHidden: Bool, type id: String) throws {
        try database.pool.write { try $0.execute(sql: "UPDATE linkType SET hidden = ? WHERE id = ?", arguments: [isHidden, id]) }
    }

    /// Only for types that Drew added and no link has.
    public func deleteType(_ id: String) throws {
        try database.pool.write { db in
            guard let type = try Self.type(id, db) else { return }
            guard !type.isBuiltIn else { throw LinkError.builtInType }
            let isUsed = try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM link WHERE typeId = ?)", arguments: [id]) ?? false
            guard !isUsed else { throw LinkError.typeInUse }
            try db.execute(sql: "DELETE FROM linkType WHERE id = ?", arguments: [id])
        }
    }

    /// Two types that read the same would be impossible to tell apart when linking.
    private func checked(
        _ name: String, _ inverseName: String, isSymmetric: Bool, for id: String, _ db: Database
    ) throws -> (name: String, inverse: String) {
        guard let name = RecordRepository.cleaned(name) else { throw LinkError.emptyName }
        guard let inverse = isSymmetric ? name : RecordRepository.cleaned(inverseName) else { throw LinkError.emptyName }
        func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let taken = Set(try Self.fetchTypes(db).filter { $0.id != id }.flatMap { [folded($0.name), folded($0.inverseName)] })
        guard taken.isDisjoint(with: [folded(name), folded(inverse)]) else { throw LinkError.nameTaken }
        return (name, inverse)
    }

    private static func text(_ kinds: Set<RecordKind>?) -> String? {
        guard let kinds, kinds.count < RecordKind.allCases.count else { return nil }
        return RecordKind.allCases.filter(kinds.contains).map(\.rawValue).joined(separator: ",")
    }

    static func fetchTypes(_ db: Database) throws -> [LinkType] {
        try Row.fetchAll(db, sql: "SELECT \(typeColumns) FROM linkType ORDER BY sortOrder, id").map(Self.type)
    }
}
