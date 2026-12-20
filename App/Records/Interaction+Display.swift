import Foundation
import RosterKit

extension Interaction {
    /// An entry that was saved without a summary has its type's name.
    var title: String { details.summary.isEmpty ? details.type.title : details.summary }

    var date: Date? { Timestamp.date(from: details.occurredAt) }

    func others(than id: String) -> [RecordMatch] { participants.filter { $0.id != id } }
}

extension [RecordMatch] {
    /// Like "One, Two, and 26 more".
    func shortList(limit: Int) -> String {
        var names = prefix(limit).map(\.name)
        if count > limit { names.append("\((count - limit).formatted()) more") }
        return names.formatted(.list(type: .and))
    }

    /// What tells a record apart from another one here with the same name.
    func detail(of record: RecordMatch) -> String? {
        contains { $0.id != record.id && $0.name.lowercased() == record.name.lowercased() } ? record.detail : nil
    }
}
