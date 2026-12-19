import Foundation
import RosterKit

extension RecordLink {
    /// Like "Sample Person (co-chair)".
    var title: String { other.name + (details.role.map { " (\($0))" } ?? "") }

    /// The second line: when it was and the note. Past links also say what they were, and records in `links` that share a
    /// name say more about themselves.
    func caption(in links: LinkNames) -> String? {
        let isPast = isPast(on: Timestamp.day(from: .now))
        let parts = [links.isShared(other) ? other.detail : nil, isPast ? "\(label.text), past" : nil, details.dates, details.note]
            .compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The names in a list of links.
struct LinkNames {
    private var ids: [String: Set<String>] = [:]

    init(_ links: [RecordLink]) {
        for link in links { ids[link.other.name.lowercased(), default: []].insert(link.other.id) }
    }

    /// True if a different record in the list has the same name.
    func isShared(_ record: RecordMatch) -> Bool { ids[record.name.lowercased()].map { $0.count > 1 } ?? false }
}

/// A record's links, the way the detail column shows them.
struct LinkGroups {
    struct Group: Identifiable {
        let label: LinkLabel
        fileprivate(set) var links: [RecordLink]
        var id: LinkLabel { label }
    }

    /// One for each way they read. Two link types can read the same if they're for different kinds of records.
    let current: [Group]
    let past: [RecordLink]

    /// - Parameter links: In the order of their labels. On an event, attendees are first.
    init(_ links: [RecordLink], today: String = Timestamp.day(from: .now)) {
        past = links.filter { $0.isPast(on: today) }
        var groups: [Group] = []
        var places: [String: Int] = [:]
        for link in links where !link.isPast(on: today) {
            if let place = places[link.label.text.lowercased()] {
                groups[place].links.append(link)
            } else {
                places[link.label.text.lowercased()] = groups.count
                groups.append(Group(label: link.label, links: [link]))
            }
        }
        current = groups
    }
}
