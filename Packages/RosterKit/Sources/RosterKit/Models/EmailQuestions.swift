/// What an email that's being logged can't settle by itself.
public struct EmailQuestions: Codable, Hashable, Sendable {
    /// An address that more than one record has, or only ones in the Archive.
    public struct Shared: Codable, Hashable, Sendable {
        public let address: String
        public let recordIDs: [String]
    }

    /// Whoever isn't in Roster.
    public let strangers: [EmailHeaders.Mailbox]
    public let shared: [Shared]
    public let isMissingDate: Bool
    /// Whoever has the address of a record with another name. Two people can share one, so it may be someone else.
    public let otherNames: [EmailHeaders.Mailbox]

    init(strangers: [EmailHeaders.Mailbox], shared: [Shared], isMissingDate: Bool, otherNames: [EmailHeaders.Mailbox] = []) {
        (self.strangers, self.shared, self.isMissingDate, self.otherNames) = (strangers, shared, isMissingDate, otherNames)
    }

    /// A draft from before 1.0 has no other names.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        strangers = try values.decode([EmailHeaders.Mailbox].self, forKey: .strangers)
        shared = try values.decode([Shared].self, forKey: .shared)
        isMissingDate = try values.decode(Bool.self, forKey: .isMissingDate)
        otherNames = try values.decodeIfPresent([EmailHeaders.Mailbox].self, forKey: .otherNames) ?? []
    }

    /// - Parameter found: The records with each address, by the address in lowercase.
    /// - Returns: The records that are clearly in it, and the rest.
    public static func sorting(_ email: EmailHeaders, found: [String: [RecordMatch]]) -> (recordIDs: [String], left: EmailQuestions) {
        var ids: [String] = [], strangers: [EmailHeaders.Mailbox] = [], shared: [Shared] = [], otherNames: [EmailHeaders.Mailbox] = []
        for person in email.people {
            let all = found[person.address.lowercased()] ?? [], active = all.filter { !$0.isArchived }
            if all.isEmpty {
                strangers.append(person)
            } else if active.count == 1 {
                if !ids.contains(active[0].id) { ids.append(active[0].id) }
                if isAnotherName(person.name, than: active[0].name) { otherNames.append(person) }
            } else {
                shared.append(Shared(address: person.address, recordIDs: (active.isEmpty ? all : active).map(\.id)))
            }
        }
        return (ids, EmailQuestions(strangers: strangers, shared: shared, isMissingDate: email.date == nil, otherNames: otherNames))
    }

    /// True if they have no word in common.
    private static func isAnotherName(_ name: String?, than known: String) -> Bool {
        func words(_ name: String) -> Set<String> {
            Set(name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
        let theirs = words(name ?? "")
        return !theirs.isEmpty && theirs.isDisjoint(with: words(known))
    }
}
