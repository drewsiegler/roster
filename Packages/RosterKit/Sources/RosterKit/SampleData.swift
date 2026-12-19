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
                let created = timestamp(daysFromNow: -Int.random(in: 0...400, using: &random))
                try insert.execute(arguments: [
                    id, kind, "Sample \(title) \(number)", kind == .person ? "\(title) \(number), Sample" : nil,
                    categories[kind]?.randomElement(using: &random),
                    kind == .campaign ? RecordRepository.statuses.randomElement(using: &random) : nil,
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
