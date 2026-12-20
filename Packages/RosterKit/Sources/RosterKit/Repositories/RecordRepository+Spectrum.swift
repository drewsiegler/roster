import GRDB

extension RecordRepository {
    /// Records with a link to an issue, or to a campaign or event about it. They belong in its Spectrum even without a stance.
    ///
    /// - Parameter today: Links that ended before this day don't count.
    static func idsLinked(to issueID: String, today: String, _ db: Database) throws -> Set<String> {
        // People and orgs are on either end of a link. Campaigns and events are always the ones that are about something.
        try String.fetchSet(
            db, sql: """
                WITH now AS MATERIALIZED (SELECT fromId, toId, typeId FROM link WHERE isCurrent = 1 AND (endedOn IS NULL OR endedOn >= :today)),
                about AS MATERIALIZED (SELECT :issue AS id UNION SELECT fromId FROM now WHERE toId = :issue AND typeId = :about)
                SELECT fromId FROM now WHERE toId IN about UNION SELECT toId FROM now WHERE fromId IN about
                """, arguments: ["issue": issueID, "today": today, "about": BuiltInLinkType.about.id])
    }
}
