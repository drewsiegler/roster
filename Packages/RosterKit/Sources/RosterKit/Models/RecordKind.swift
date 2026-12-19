import GRDB

public enum RecordKind: String, CaseIterable, Codable, Sendable {
    case person, org, campaign, event, place, issue
}

extension RecordKind: DatabaseValueConvertible {}
