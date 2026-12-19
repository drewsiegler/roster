import Foundation
import Testing
@testable import RosterKit

struct TimestampTests {
    /// A campaign that starts on the 19th starts on the 19th everywhere, whatever the time zone.
    @Test(arguments: ["America/Los_Angeles", "Pacific/Auckland", "UTC"])
    func daysStayTheSameDay(zone: String) throws {
        let zone = try #require(TimeZone(identifier: zone))
        for day in ["2026-12-19", "2026-03-08", "2027-01-01"] {
            let date = try #require(Timestamp.date(fromDay: day, in: zone))
            #expect(Timestamp.day(from: date, in: zone) == day)
        }
        #expect(Timestamp.date(fromDay: "soon", in: zone) == nil)
    }
}
