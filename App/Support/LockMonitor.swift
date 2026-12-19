import AppKit
import RosterKit

enum LockReason: String {
    case menu, idle, screenLocked, displayAsleep, systemSleep, userSwitched, quitting
}

/// Calls `onLock` whenever Roster should lock by itself.
@MainActor
final class LockMonitor: NSObject {
    /// Apple doesn't document this name. If it ever stops being sent, display sleep and the idle timer still lock the app.
    static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")

    var timeout: Duration {
        didSet {
            tracker.timeout = timeout
            startIdleTimer()
        }
    }

    private let onLock: @MainActor (LockReason) -> Void
    private var tracker: IdleTracker
    private var idleTimer: Task<Void, Never>?
    private var eventMonitor: Any?
    /// Stops macOS from slowing the idle timer down while Roster is in the background.
    private var activity: (any NSObjectProtocol)?

    init(
        timeout: Duration,
        workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
        distributed: DistributedNotificationCenter = .default(),
        screenLocked: Notification.Name = LockMonitor.screenLockedNotification,
        application: NotificationCenter = .default,
        onLock: @escaping @MainActor (LockReason) -> Void
    ) {
        self.timeout = timeout
        self.onLock = onLock
        tracker = IdleTracker(timeout: timeout, now: .now)
        super.init()

        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(userSwitched), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        // Without `.deliverImmediately`, this waits until Roster is the active app.
        distributed.addObserver(
            self, selector: #selector(screenLocked(_:)), name: screenLocked, object: nil, suspensionBehavior: .deliverImmediately)
        application.addObserver(self, selector: #selector(willQuit), name: NSApplication.willTerminateNotification, object: nil)
        application.addObserver(self, selector: #selector(becameActive), name: NSApplication.didBecomeActiveNotification, object: nil)

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [
            .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .mouseMoved, .scrollWheel, .gesture,
        ]) { [weak self] event in
            MainActor.assumeIsolated { self?.recordActivity() }
            return event
        }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Locking when idle")
        startIdleTimer()
    }

    isolated deinit {
        idleTimer?.cancel()
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }

    /// Call this when Drew does something in Roster. If the time had already run out, it locks instead.
    func recordActivity() {
        let now = ContinuousClock.now
        if tracker.remaining(at: now) == .zero { onLock(.idle) }
        tracker.recordActivity(at: now)
    }

    /// Starts the idle time over, for when Drew has just unlocked the app.
    func restart() {
        tracker.recordActivity(at: .now)
    }

    private func startIdleTimer() {
        idleTimer?.cancel()
        idleTimer = Task { [weak self] in
            while !Task.isCancelled {
                guard let remaining = self?.tracker.remaining(at: .now) else { return }
                if remaining == .zero {
                    self?.recordActivity()
                } else {
                    try? await Task.sleep(for: remaining, clock: .continuous)
                }
            }
        }
    }

    @objc private func displaySlept() { onLock(.displayAsleep) }
    @objc private func systemWillSleep() { onLock(.systemSleep) }
    @objc private func userSwitched() { onLock(.userSwitched) }
    @objc private func screenLocked(_ notification: Notification) { onLock(.screenLocked) }
    @objc private func willQuit() { onLock(.quitting) }
    @objc private func becameActive() { recordActivity() }
}
