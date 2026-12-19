import Foundation
import RosterKit

/// A record's links, the way the detail column shows them.
struct LinkGroups {
    struct Group: Identifiable {
        let label: LinkLabel
        let links: [RecordLink]
        var id: LinkLabel { label }
    }

    /// One for each label.
    let current: [Group]
    let past: [RecordLink]

    /// - Parameter links: In the order of their labels. On an event, attendees are first.
    init(_ links: [RecordLink], today: String = Timestamp.day(from: .now)) {
        past = links.filter { $0.isPast(on: today) }
        var groups: [Group] = []
        for link in links where !link.isPast(on: today) {
            if let last = groups.last, last.label == link.label {
                groups[groups.count - 1] = Group(label: link.label, links: last.links + [link])
            } else {
                groups.append(Group(label: link.label, links: [link]))
            }
        }
        current = groups
    }
}
