/// Works out how long until the app has been idle for long enough to lock.
///
/// `ContinuousClock` keeps running while the Mac sleeps, so time asleep counts as idle.
public struct IdleTracker: Sendable {
    public var timeout: Duration
    private var lastActivity: ContinuousClock.Instant

    public init(timeout: Duration, now: ContinuousClock.Instant) {
        self.timeout = timeout
        lastActivity = now
    }

    public mutating func recordActivity(at now: ContinuousClock.Instant) {
        lastActivity = now
    }

    /// Zero once the app should lock.
    public func remaining(at now: ContinuousClock.Instant) -> Duration {
        max(.zero, timeout - lastActivity.duration(to: now))
    }
}
