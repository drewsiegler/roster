/// What an email that's being logged can't settle by itself.
public struct EmailQuestions: Codable, Hashable, Sendable {
    /// An address that more than one record has.
    public struct Shared: Codable, Hashable, Sendable {
        public let address: String
        public let recordIDs: [String]
    }

    /// Whoever isn't in Roster.
    public let strangers: [EmailHeaders.Mailbox]
    public let shared: [Shared]
    public let isMissingDate: Bool

    /// - Parameter found: The records with each address, by the address in lowercase.
    /// - Returns: The records that are clearly in it, and the rest.
    public static func sorting(_ email: EmailHeaders, found: [String: [RecordMatch]]) -> (recordIDs: [String], left: EmailQuestions) {
        var ids: [String] = [], strangers: [EmailHeaders.Mailbox] = [], shared: [Shared] = []
        for person in email.people {
            let matches = found[person.address.lowercased()] ?? []
            switch matches.count {
            case 0: strangers.append(person)
            case 1: if !ids.contains(matches[0].id) { ids.append(matches[0].id) }
            default: shared.append(Shared(address: person.address, recordIDs: matches.map(\.id)))
            }
        }
        return (ids, EmailQuestions(strangers: strangers, shared: shared, isMissingDate: email.date == nil))
    }
}
