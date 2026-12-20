#if DEBUG
import Foundation
import GRDB

/// Obviously fake records for trying Roster out. Never built into Release.
public enum SampleData {
    private static let words = """
        tangerines banner clipboard rally kitchen table bicycle lantern umbrella garden ladder mural whistle picnic ribbon \
        teapot window harbor meadow pebble marble cushion puzzle kettle saddle cobbler pumpkin walnut thimble compass ferry \
        orchard trumpet blanket button candle drum easel fiddle gazebo hammock igloo jigsaw kite locket mitten napkin
        """.split(separator: " ").map(String.init)
    private static let tags = [
        "Arts", "Bikes", "Childcare", "Climate", "Education", "Elections", "Food", "Health", "Housing", "Interpreter",
        "Labor", "Libraries", "Media", "Parks", "Phone bank", "Seniors", "Students", "Transit", "Weekend", "Youth",
    ]
    private static let categories: [RecordKind: [String]] = [
        .org: ["nonprofit", "union", "faith community", "mutual aid", "tenant group", "school"],
        .event: ["meeting", "action", "hearing", "training", "fundraiser", "social"],
        .place: ["council district", "school district", "neighborhood", "city"],
    ]

    /// Adds `count` records in one go. Each has a 60-word note, and exactly one note contains "zanzibar".
    public static func generate(count: Int, into database: AppDatabase) throws {
        var random = Generator()
        let now = Date.now
        func timestamp(daysFromNow days: Int) -> String { Timestamp.string(from: now.addingTimeInterval(Double(days) * 86_400)) }

        try database.pool.write { db in
            var tagIDs: [String] = []
            for name in tags {
                try db.execute(sql: "INSERT OR IGNORE INTO tag (id, name) VALUES (?, ?)", arguments: [UUID().uuidString, name])
                tagIDs.append(try String.fetchOne(db, sql: "SELECT id FROM tag WHERE name = ?", arguments: [name])!)
            }
            let insert = try db.makeStatement(sql: """
                INSERT INTO record (id, kind, name, sortName, category, status, pronouns, email, phone, website, address,
                  startsAt, endsAt, engagementRank, notes, createdAt, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """)
            var made: [RecordKind: [String]] = [:]
            let addTag = try db.makeStatement(sql: "INSERT OR IGNORE INTO recordTag (recordId, tagId) VALUES (?, ?)")

            for index in 0..<count {
                let kind = kind(at: index)
                let number = String(format: "%04d", index + 1)
                let title = kind == .person ? "Person" : kind == .org ? "Org" : kind.rawValue.capitalized
                var note = (0..<60).map { _ in words.randomElement(using: &random)! }
                if index == count / 2 { note.append("zanzibar") }
                let start = Int.random(in: -200...200, using: &random)
                func date(_ days: Int) -> String? {
                    switch kind {
                    case .event: timestamp(daysFromNow: days)
                    case .campaign: String(timestamp(daysFromNow: days).prefix(10))
                    default: nil
                    }
                }
                let hasContact = kind == .person || kind == .org
                let rank: Int? = switch kind {
                case .person: index % 6 == 0 ? nil : Int.random(in: 1...5, using: &random)
                case .org: index % 5 == 0 ? nil : [-5, -4, -3, -2, -1, 1, 2, 3, 4, 5].randomElement(using: &random)
                default: nil
                }
                let id = UUID().uuidString
                made[kind, default: []].append(id)
                let created = timestamp(daysFromNow: -Int.random(in: 0...400, using: &random))
                try insert.execute(arguments: [
                    id, kind, "Sample \(title) \(number)", kind == .person ? "\(title) \(number), Sample" : nil,
                    categories[kind]?.randomElement(using: &random),
                    kind == .campaign ? RecordField.statuses.randomElement(using: &random) : nil,
                    kind == .person ? ["she/her", "he/him", "they/them", nil].randomElement(using: &random)! : nil,
                    hasContact ? "sample\(number)@example.org" : nil,
                    hasContact ? "555-01" + number.suffix(2) : nil,
                    kind == .org ? "https://example.org/\(number)" : nil,
                    kind == .place || kind == .event ? "\(index + 1) Example Street" : nil,
                    date(start), date(start + 1), rank, note.joined(separator: " "), created, created,
                ])
                for _ in 0..<Int.random(in: 0...3, using: &random) {
                    try addTag.execute(arguments: [id, tagIDs.randomElement(using: &random)!])
                }
            }
            try addLinks(between: made, createdAt: Timestamp.string(from: now), &random, db)
            try addEntries(with: (made[.person] ?? []) + (made[.org] ?? []), now: now, &random, db)
        }
    }

    /// Fills in one column of each type for every person and org. Columns that are there already are used again.
    public static func addColumns(to database: AppDatabase) throws {
        var random = Generator()
        let repository = FieldRepository(database)
        func some(_ count: Int) -> String { (0..<count).map { _ in words.randomElement(using: &random)! }.joined(separator: " ") }
        for kind in [RecordKind.person, .org] {
            for type in FieldType.allCases {
                let name = "Sample \(type.rawValue)"
                let choices = type.hasChoices ? ["North", "East", "South", "West", "Downtown"].map { CustomField.Choice(name: $0) } : []
                let field = try repository.fields().first { $0.kind == kind && $0.name == name }
                    ?? repository.save(CustomField(kind: kind, name: name, type: type, choices: choices))
                try database.pool.write { db in
                    let insert = try db.makeStatement(sql: "INSERT OR REPLACE INTO fieldValue (recordId, fieldId, value) VALUES (?, ?, ?)")
                    for id in try String.fetchAll(db, sql: "SELECT id FROM record WHERE kind = ?", arguments: [kind]) {
                        let value: String? = switch type {
                        case .text: some(2)
                        case .longText: some(20)
                        case .number: String(Int.random(in: 0...500, using: &random))
                        case .date: Timestamp.day(from: .now.addingTimeInterval(-Double.random(in: 0...(900 * 86_400), using: &random)))
                        case .checkbox: "1"
                        case .choice, .multiChoice: field.value(choosing: field.choices.filter { _ in Bool.random(using: &random) }.map(\.id))
                        case .url: "https://example.org/\(some(1))"
                        }
                        if let value { try insert.execute(arguments: [id, field.id, value]) }
                    }
                }
            }
        }
    }

    /// Twelve stances for every person and org, on ten issues over the last three years. Issues are made if there are fewer.
    public static func addStances(to database: AppDatabase) throws {
        var random = Generator()
        let repository = StanceRepository(database)
        for number in try repository.issues().count..<max(10, repository.issues().count) {
            _ = try RecordRepository(database).create(.issue, name: "Sample Issue \(number + 1)")
        }
        let issues = try repository.issues().prefix(10).map(\.id)
        let createdAt = Timestamp.string(from: .now)
        try database.pool.write { db in
            let insert = try db.makeStatement(
                sql: "INSERT INTO stance (id, recordId, issueId, level, note, recordedOn, createdAt) VALUES (?, ?, ?, ?, ?, ?, ?)")
            for id in try String.fetchAll(db, sql: "SELECT id FROM record WHERE kind IN ('person', 'org')") {
                for _ in 0..<12 {
                    let note = Int.random(in: 0..<4, using: &random) == 0 ? "Sample: " + words.randomElement(using: &random)! : nil
                    try insert.execute(arguments: [
                        UUID().uuidString, id, issues.randomElement(using: &random)!, Int.random(in: -2...2, using: &random), note,
                        Timestamp.day(from: .now.addingTimeInterval(-Double.random(in: 0...(1_000 * 86_400), using: &random))), createdAt,
                    ])
                }
            }
        }
    }

    /// Most people are in an org, and the first org has 300 members.
    private static func addLinks(between made: [RecordKind: [String]], createdAt: String, _ random: inout Generator, _ db: Database) throws {
        let insert = try db.makeStatement(
            sql: "INSERT INTO link (id, fromId, typeId, toId, role, endedOn, isCurrent, createdAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
        func link(_ from: String, _ type: BuiltInLinkType, _ to: String?, role: String? = nil, isPast: Bool = false) throws {
            guard let to else { return }
            try insert.execute(arguments: [UUID().uuidString, from, type.id, to, role, isPast ? "2020-01-01" : nil, !isPast, createdAt])
        }
        let people = made[.person] ?? [], orgs = made[.org] ?? []
        for (index, person) in people.enumerated() {
            if index % 8 != 7 {
                let org = index < 300 ? orgs.first : orgs.randomElement(using: &random)
                try link(person, .memberOf, org, role: index % 10 == 0 ? "co-chair" : nil, isPast: index % 15 == 14)
            }
            if index % 5 == 1 { try link(person, .knows, people[index - 1]) }
            if index % 6 == 0 { try link(person, .attended, made[.event]?.randomElement(using: &random)) }
        }
        for org in orgs where Bool.random(using: &random) { try link(org, .involvedIn, made[.campaign]?.randomElement(using: &random)) }
    }

    /// Two entries for every person or org, spread over the last two years. Most have one to three of them in it, and every
    /// 50th is a big meeting. One in 20 has a follow-up, some of them overdue.
    private static func addEntries(with ids: [String], now: Date, _ random: inout Generator, _ db: Database) throws {
        let insert = try db.makeStatement(
            sql: "INSERT INTO interaction (id, type, occurredAt, summary, body, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)")
        let addParticipant = try db.makeStatement(sql: "INSERT OR IGNORE INTO interactionParticipant (interactionId, recordId) VALUES (?, ?)")
        func some(_ count: Int) -> String { (0..<count).map { _ in words.randomElement(using: &random)! }.joined(separator: " ") }
        for index in 0..<ids.count * 2 {
            let id = UUID().uuidString
            let isBig = index % 50 == 49
            let date = Timestamp.string(from: now.addingTimeInterval(-Double.random(in: 0...(730 * 86_400), using: &random)))
            let type = isBig ? InteractionType.meeting : InteractionType.allCases.randomElement(using: &random)!
            try insert.execute(arguments: [id, type, date, "Sample: " + some(3), index % 3 == 0 ? some(20) : "", date, date])
            for _ in 0..<(isBig ? 40 : Int.random(in: 1...3, using: &random)) {
                try addParticipant.execute(arguments: [id, ids.randomElement(using: &random)!])
            }
        }
        for id in ids where Int.random(in: 0..<20, using: &random) == 0 {
            let day = Timestamp.day(from: now.addingTimeInterval(Double(Int.random(in: -10...40, using: &random)) * 86_400))
            try db.execute(sql: "UPDATE record SET followUpOn = ?, followUpNote = ? WHERE id = ?", arguments: [day, "Ask about the " + some(1), id])
        }
    }

    /// Mostly people, some orgs, and a few of everything else.
    private static func kind(at index: Int) -> RecordKind {
        switch index % 20 {
        case 0..<13: .person
        case 13..<16: .org
        case 16: .campaign
        case 17: .event
        case 18: .place
        default: .issue
        }
    }

    /// The same data every time.
    private struct Generator: RandomNumberGenerator {
        private var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }
}
#endif
