import GRDB

/// Changes the ladders themselves. Ranks always go 1, 2, 3… and −1, −2, −3…, so adding or removing a level renumbers the
/// ones past it, and every record goes along.
public struct LadderRepository: Sendable {
    /// The most levels a ladder can have.
    public static let limit = 7
    private let database: AppDatabase

    public init(_ database: AppDatabase) { self.database = database }

    /// Every level, from most opposed to most engaged, now and after every change.
    public func observeLevels() -> AsyncThrowingStream<[LevelUse], any Error> {
        database.observe(["engagementLevel", "record"]) { db in
            let levels = try Self.fetchLevels(db)
            let sql = "SELECT kind || ' ' || engagementRank, count(*) FROM record WHERE engagementRank IS NOT NULL GROUP BY 1"
            let counts = Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: sql).map { ($0[0] as String, $0[1] as Int) })
            return levels.map { LevelUse(level: $0, count: counts[$0.id] ?? 0) }
        }
    }

    /// How many records are on a level, archived ones included.
    public func countUsing(_ level: EngagementLevel) throws -> Int {
        try database.pool.read { db in
            try Self.checkIsThere(level, db)
            let sql = "SELECT count(*) FROM record WHERE kind = ? AND engagementRank = ?"
            return try Int.fetchOne(db, sql: sql, arguments: [level.kind, level.rank]) ?? 0
        }
    }

    /// - Returns: The name it has now, without extra spaces.
    @discardableResult
    public func rename(_ level: EngagementLevel, to name: String) throws -> String {
        try database.pool.write { db in
            try Self.checkIsThere(level, db)
            let name = try Self.checked(name, level.kind, except: level, db)
            try db.execute(
                sql: "UPDATE engagementLevel SET name = ? WHERE kind = ? AND rank = ?", arguments: [name, level.kind, level.rank])
            return name
        }
    }

    /// - Parameter above: The level it goes past, further from zero. Nil to make it the first step.
    @discardableResult
    public func add(_ name: String, above: Int?, adversarial: Bool, kind: RecordKind) throws -> LadderChange {
        try database.pool.write { db in
            guard RecordField.fields(for: kind).contains(.engagement), kind == .org || !adversarial else { throw LadderError.gone }
            var ladder = try Self.ladder(kind, adversarial: adversarial, db)
            guard let index = above.map({ rank in ladder.firstIndex { $0.rank == rank }.map { $0 + 1 } }) ?? 0 else { throw LadderError.gone }
            let name = try Self.checked(name, kind, db)
            guard ladder.count < Self.limit else { throw LadderError.full }
            // 0 is never a level's rank, so it can't be mistaken for one that moved.
            ladder.insert(EngagementLevel(kind: kind, rank: 0, name: name), at: index)
            return try Self.renumber(ladder, adversarial: adversarial, LadderChange(kind: kind), db)
        }
    }

    /// - Parameter target: The level its records go to, on the same ladder. Nil for no level.
    @discardableResult
    public func remove(_ level: EngagementLevel, movingTo target: Int?) throws -> LadderChange {
        try database.pool.write { db in
            try Self.checkIsThere(level, db)
            var ladder = try Self.ladder(level.kind, adversarial: level.isAdversarial, db)
            guard ladder.count > 1 || level.isAdversarial else { throw LadderError.lastLevel }
            ladder.removeAll { $0.rank == level.rank }
            guard target == nil || ladder.contains(where: { $0.rank == target }) else { throw LadderError.gone }
            let change = LadderChange(kind: level.kind, removed: level.rank, replacement: target)
            return try Self.renumber(ladder, adversarial: level.isAdversarial, change, db)
        }
    }

    /// Numbers a ladder from its first step, and moves the records along. This isn't an edit, so `updatedAt` stays.
    ///
    /// - Parameters:
    ///   - ladder: The levels in their new order, with their old ranks.
    ///   - change: What's known so far. Its replacement is still an old rank.
    private static func renumber(_ ladder: [EngagementLevel], adversarial: Bool, _ change: LadderChange, _ db: Database) throws -> LadderChange {
        var change = change
        let numbered = ladder.enumerated().map { index, level in
            (old: level.rank, new: EngagementLevel(kind: level.kind, rank: (index + 1) * (adversarial ? -1 : 1), name: level.name))
        }
        for level in numbered where level.old != 0 && level.old != level.new.rank { change.ranks[level.old] = level.new.rank }
        change.replacement = change.replacement.map { change.ranks[$0] ?? $0 }

        // In one step, so nobody is moved twice.
        var moves = change.ranks.map { "WHEN \($0) THEN \($1)" }
        if let removed = change.removed { moves.append("WHEN \(removed) THEN \(change.replacement.map(String.init) ?? "NULL")") }
        if !moves.isEmpty {
            let moving = (Array(change.ranks.keys) + [change.removed].compactMap(\.self)).map(String.init).joined(separator: ", ")
            try db.execute(
                sql: """
                    UPDATE record SET engagementRank = CASE engagementRank \(moves.joined(separator: " ")) END
                    WHERE kind = ? AND engagementRank IN (\(moving))
                    """,
                arguments: [change.kind])
        }
        try db.execute(sql: "DELETE FROM engagementLevel WHERE kind = ? AND (rank < 0) = ?", arguments: [change.kind, adversarial])
        for level in numbered.map(\.new) {
            try db.execute(
                sql: "INSERT INTO engagementLevel (kind, rank, name) VALUES (?, ?, ?)", arguments: [level.kind, level.rank, level.name])
        }
        return change
    }

    static func fetchLevels(_ db: Database) throws -> [EngagementLevel] {
        try Row.fetchAll(db, sql: "SELECT kind, rank, name FROM engagementLevel ORDER BY kind, rank")
            .map { EngagementLevel(kind: $0[0], rank: $0[1], name: $0[2]) }
    }

    /// One ladder, from its first step.
    private static func ladder(_ kind: RecordKind, adversarial: Bool, _ db: Database) throws -> [EngagementLevel] {
        try fetchLevels(db).filter { $0.kind == kind && $0.isAdversarial == adversarial }.sorted { abs($0.rank) < abs($1.rank) }
    }

    private static func checkIsThere(_ level: EngagementLevel, _ db: Database) throws {
        guard try fetchLevels(db).contains(level) else { throw LadderError.gone }
    }

    /// Tidies a name, and makes sure that no other level in the same menu has it.
    private static func checked(_ name: String, _ kind: RecordKind, except: EngagementLevel? = nil, _ db: Database) throws -> String {
        guard let name = RecordRepository.cleaned(name) else { throw LadderError.emptyName }
        let others = try fetchLevels(db).filter { $0.kind == kind && $0 != except }
        guard !others.contains(where: { $0.name.readsAs == name.readsAs }) else { throw LadderError.nameTaken }
        return name
    }
}
