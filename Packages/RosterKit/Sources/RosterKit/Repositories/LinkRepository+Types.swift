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
            let type = try checked(
                LinkType(
                    id: id, name: name, inverseName: inverseName, isSymmetric: isSymmetric, fromKinds: fromKinds,
                    toKinds: isSymmetric ? fromKinds : toKinds, isBuiltIn: false, isHidden: false), db)
            try db.execute(
                sql: """
                    INSERT INTO linkType (id, name, inverseName, symmetric, fromKinds, toKinds, sortOrder, builtIn, hidden)
                    SELECT ?, ?, ?, ?, ?, ?, ifnull(max(sortOrder), 0) + 1, 0, 0 FROM linkType
                    """,
                arguments: [id, type.name, type.inverseName, isSymmetric, Self.text(type.fromKinds), Self.text(type.toKinds)])
            return try Self.type(id, db)!
        }
    }

    public func renameType(_ id: String, name: String, inverseName: String) throws {
        try database.pool.write { db in
            guard var type = try Self.type(id, db) else { return }
            type.name = name
            type.inverseName = inverseName
            type = try checked(type, db)
            try db.execute(sql: "UPDATE linkType SET name = ?, inverseName = ? WHERE id = ?", arguments: [type.name, type.inverseName, id])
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

    /// Tidies the names, and makes sure that no two ways to link the same kinds of records read the same. Drew couldn't
    /// tell them apart. Hidden types count, because Drew can show them again.
    private func checked(_ type: LinkType, _ db: Database) throws -> LinkType {
        guard let name = RecordRepository.cleaned(type.name) else { throw LinkError.emptyName }
        guard let inverseName = type.isSymmetric ? name : RecordRepository.cleaned(type.inverseName) else { throw LinkError.emptyName }
        var type = type
        type.name = name
        type.inverseName = inverseName
        let others = try Self.fetchTypes(db).filter { $0.id != type.id }
        for from in RecordKind.allCases {
            for to in RecordKind.allCases {
                let texts = Self.texts([type], from, to)
                guard Set(texts).count == texts.count else { throw LinkError.sameFromBothSides }
                guard Set(texts).isDisjoint(with: Self.texts(others, from, to)) else { throw LinkError.nameTaken }
            }
        }
        return type
    }

    /// Every way to link these kinds, ignoring case, accents and extra spaces.
    private static func texts(_ types: [LinkType], _ from: RecordKind, _ to: RecordKind) -> [String] {
        let shown = types.map { type in
            var type = type
            type.isHidden = false
            return type
        }
        return LinkType.labels(in: shown, from: [from], to: to)
            .map { label in
                label.text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
    }

    private static func text(_ kinds: Set<RecordKind>?) -> String? {
        guard let kinds, kinds.count < RecordKind.allCases.count else { return nil }
        return RecordKind.allCases.filter(kinds.contains).map(\.rawValue).joined(separator: ",")
    }

    static func fetchTypes(_ db: Database) throws -> [LinkType] {
        try Row.fetchAll(db, sql: "SELECT \(typeColumns) FROM linkType ORDER BY sortOrder, id").map(Self.type)
    }
}
