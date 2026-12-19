import AppKit
import Testing
@testable import Roster

@MainActor
struct LockMonitorTests {
    private final class Log { var reasons: [LockReason] = [] }

    private let log = Log()
    private let workspace = NotificationCenter()
    private let application = NotificationCenter()
    /// A made-up name, so the test never tells other apps that the screen is locked.
    private let screenLocked = Notification.Name("io.github.drewsiegler.roster.tests.\(UUID().uuidString)")

    private func makeMonitor(timeout: Duration = .seconds(300)) -> LockMonitor {
        let log = log
        return LockMonitor(
            timeout: timeout, workspace: workspace, distributed: .default(), screenLocked: screenLocked,
            application: application, onLock: { log.reasons.append($0) })
    }

    @Test func locksOnSleepUserSwitchAndQuit() {
        let monitor = makeMonitor()
        workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        workspace.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        application.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(log.reasons == [.displayAsleep, .systemSleep, .userSwitched, .quitting])
        withExtendedLifetime(monitor) {}
    }

    @Test func locksWhenTheScreenLocks() async throws {
        let monitor = makeMonitor()
        DistributedNotificationCenter.default().postNotificationName(screenLocked, object: nil, deliverImmediately: true)
        for _ in 0..<40 where log.reasons.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(log.reasons == [.screenLocked])
        withExtendedLifetime(monitor) {}
    }

    @Test func locksWhenIdle() async throws {
        let monitor = makeMonitor(timeout: .milliseconds(200))
        try await Task.sleep(for: .milliseconds(100))
        #expect(log.reasons.isEmpty)
        for _ in 0..<40 where log.reasons.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(log.reasons.first == .idle)
        withExtendedLifetime(monitor) {}
    }

    @Test func activityPutsOffTheIdleLock() async throws {
        let monitor = makeMonitor(timeout: .milliseconds(600))
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(200))
            monitor.recordActivity()
        }
        #expect(log.reasons.isEmpty)
    }

    @Test func aShorterTimeoutAppliesWithoutWaitingForTheOldOne() async throws {
        let monitor = makeMonitor(timeout: .seconds(300))
        monitor.timeout = .milliseconds(100)
        for _ in 0..<40 where log.reasons.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(log.reasons.first == .idle)
    }
}
