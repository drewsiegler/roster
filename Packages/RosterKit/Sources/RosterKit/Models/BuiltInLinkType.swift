/// The link types every database starts with.
///
/// Drew can rename them, so code that needs a certain type finds it by `id`. Never reorder or reuse the numbers.
public enum BuiltInLinkType: Int, CaseIterable, Sendable {
    case memberOf = 1, worksAt, leads, knows, introduced, coalitionPartner, chapterOf, involvedIn, targets
    case attended, hosted, partOf, about, represents, basedIn, relatedTo

    /// The same in every database.
    public var id: String {
        let number = String(rawValue)
        return "00000000-0000-4000-8000-" + String(repeating: "0", count: 12 - number.count) + number
    }

    var name: String { definition.name }
    var inverseName: String { definition.inverse }
    var fromKinds: String? { definition.from }
    var toKinds: String? { definition.to }

    private var definition: (name: String, inverse: String, from: String?, to: String?) {
        switch self {
        case .memberOf: ("member of", "members", "person", "org")
        case .worksAt: ("works at", "staff", "person", "org")
        case .leads: ("leads", "led by", "person", "org,campaign")
        case .knows: ("knows", "knows", "person", "person")
        case .introduced: ("introduced", "introduced by", "person", "person")
        case .coalitionPartner: ("coalition partner", "coalition partner", "org", "org")
        case .chapterOf: ("chapter of", "chapters", "org", "org")
        case .involvedIn: ("involved in", "involves", "person,org", "campaign")
        case .targets: ("targets", "targeted by", "campaign", "person,org")
        case .attended: ("attended", "attendees", "person", "event")
        case .hosted: ("hosted", "hosted by", "person,org", "event")
        case .partOf: ("part of", "includes", "event", "campaign")
        case .about: ("about", "addressed by", "campaign,event", "issue")
        case .represents: ("represents", "represented by", "person", "place")
        case .basedIn: ("based in", "home to", "person,org,event", "place")
        case .relatedTo: ("related to", "related to", nil, nil)
        }
    }
}
