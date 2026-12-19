import Foundation
import RosterKit

extension RecordLink {
    /// Like "Sample Person (co-chair)".
    var title: String { other.name + (details.role.map { " (\($0))" } ?? "") }

    /// When it was and the note. Past links also say what they were.
    var caption: String? {
        let isPast = isPast(on: Timestamp.day(from: .now))
        let parts = [isPast ? "\(label.text), past" : nil, details.dates, details.note].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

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
