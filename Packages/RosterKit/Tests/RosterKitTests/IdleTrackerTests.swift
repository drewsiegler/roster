import Testing
@testable import RosterKit

struct IdleTrackerTests {
    private let start = ContinuousClock.now

    @Test func countsDownFromTheLastActivity() {
        var tracker = IdleTracker(timeout: .seconds(300), now: start)
        #expect(tracker.remaining(at: start) == .seconds(300))
        #expect(tracker.remaining(at: start + .seconds(299)) == .seconds(1))
        tracker.recordActivity(at: start + .seconds(200))
        #expect(tracker.remaining(at: start + .seconds(299)) == .seconds(201))
    }

    @Test func neverGoesBelowZero() {
        let tracker = IdleTracker(timeout: .seconds(300), now: start)
        #expect(tracker.remaining(at: start + .seconds(300)) == .zero)
        #expect(tracker.remaining(at: start + .seconds(9000)) == .zero)
    }

    @Test func aShorterTimeoutAppliesRightAway() {
        var tracker = IdleTracker(timeout: .seconds(300), now: start)
        tracker.timeout = .seconds(60)
        #expect(tracker.remaining(at: start + .seconds(61)) == .zero)
    }
}
