import Synchronization

/// Tells an import that's saving off the main thread to stop. It checks between rows, from inside the database's
/// transaction, where `Task.isCancelled` can't see the task that started it.
final class StopFlag: Sendable {
    private let flag = Mutex(false)

    var isSet: Bool { flag.withLock { $0 } }

    func set() { flag.withLock { $0 = true } }
}
