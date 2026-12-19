import RosterKit

extension RecordKind {
    /// "Person", as in New Person.
    var singular: String {
        switch self {
        case .person: "Person"
        case .org: "Org"
        case .campaign: "Campaign"
        case .event: "Event"
        case .place: "Place"
        case .issue: "Issue"
        }
    }

    var plural: String {
        self == .person ? "People" : singular + "s"
    }

    var symbol: String {
        switch self {
        case .person: "person"
        case .org: "building.2"
        case .campaign: "megaphone"
        case .event: "calendar"
        case .place: "mappin.and.ellipse"
        case .issue: "exclamationmark.bubble"
        }
    }

    /// Suggestions only. Any text is allowed.
    var suggestedCategories: [String] {
        switch self {
        case .org:
            ["nonprofit", "union", "faith community", "mutual aid", "tenant group", "government body", "business", "school", "coalition", "media"]
        case .place: ["supervisorial district", "council district", "school district", "neighborhood", "city"]
        case .event: ["meeting", "action", "hearing", "training", "fundraiser", "social"]
        case .person, .campaign, .issue: []
        }
    }
}
