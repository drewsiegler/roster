import GRDB

/// What a new database starts with, from docs/SPEC.md §4. Drew can change all of it later.
enum SeedData {
    private static let personLevels = ["Contact", "Supporter", "Volunteer", "Leader", "Core"]
    private static let orgLevels = ["Aware", "Friendly", "Partner", "Coalition member", "Core partner"]
    private static let adversarialLevels = ["Wary", "Unfriendly", "Adversary", "Opposing coalition", "Lead adversary"]

    static func insert(into db: Database) throws {
        func addLadder(_ names: [String], to kind: RecordKind, sign: Int) throws {
            for (index, name) in names.enumerated() {
                try db.execute(
                    sql: "INSERT INTO engagementLevel (kind, rank, name) VALUES (?, ?, ?)",
                    arguments: [kind, sign * (index + 1), name])
            }
        }
        try addLadder(personLevels, to: .person, sign: 1)
        try addLadder(orgLevels, to: .org, sign: 1)
        try addLadder(adversarialLevels, to: .org, sign: -1)

        for (index, type) in BuiltInLinkType.allCases.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO linkType (id, name, inverseName, symmetric, fromKinds, toKinds, sortOrder, builtIn)
                    VALUES (?, ?, ?, ?, ?, ?, ?, 1)
                    """,
                arguments: [type.id, type.name, type.inverseName, type.name == type.inverseName, type.fromKinds, type.toKinds, index])
        }
    }
}
