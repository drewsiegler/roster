import Foundation
import RosterKit

/// A link's details as Drew types them.
struct LinkDraft: Equatable {
    var role = ""
    var started = ""
    var ended = ""
    var note = ""
    var isCurrent = true
}

extension LinkDraft {
    init(_ details: LinkDetails) {
        self.init(
            role: details.role ?? "", started: LinkDetails.typed(details.startedOn), ended: LinkDetails.typed(details.endedOn),
            note: details.note ?? "", isCurrent: details.isCurrent)
    }

    /// True if the end date has passed, which makes a link past no matter what else it says.
    var isOver: Bool {
        guard let end = try? details.endedOn else { return false }
        return end < Timestamp.day(from: .now)
    }

    var details: LinkDetails {
        get throws {
            func day(_ text: String) throws -> String? {
                let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                guard let date = TypedDate.date(text, isDay: true) else { throw LinkError.invalidDate }
                return Timestamp.day(from: date)
            }
            return LinkDetails(role: role, startedOn: try day(started), endedOn: try day(ended), note: note, isCurrent: isCurrent).tidied
        }
    }
}

extension LinkDetails {
    /// Like "since 1/2/2025". Nil without any dates.
    var dates: String? {
        switch (startedOn, endedOn) {
        case (nil, nil): nil
        case (_?, nil): "since \(Self.typed(startedOn))"
        case (nil, _?): "until \(Self.typed(endedOn))"
        case (_?, _?): "\(Self.typed(startedOn)) – \(Self.typed(endedOn))"
        }
    }

    /// A day the way Drew types it.
    static func typed(_ day: String?) -> String {
        day.flatMap { Timestamp.date(fromDay: $0) }.map { TypedDate.text($0, isDay: true) } ?? ""
    }
}
