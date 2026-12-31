import Foundation
import Network

/// Monitors system network reachability transitions and fires `onRegained` strictly when
/// transitioning from an unsatisfied path to a satisfied path.
public final class NetworkRecoveryMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "dev.sqdevs.substracker.network-recovery")
    private var monitor: NWPathMonitor?
    private var lastSatisfied: Bool?
    private var onNetworkRegained: (@Sendable () -> Void)?

    public init() {}

    public func start(onRegained: @escaping @Sendable () -> Void) {
        stop()
        let pathMonitor = NWPathMonitor()
        lock.lock()
        self.onNetworkRegained = onRegained
        self.lastSatisfied = nil
        self.monitor = pathMonitor
        lock.unlock()

        pathMonitor.pathUpdateHandler = { [weak self] path in
            self?.processPathSatisfaction(path.status == .satisfied)
        }
        pathMonitor.start(queue: queue)
    }

    public func stop() {
        lock.lock()
        let existing = monitor
        monitor = nil
        onNetworkRegained = nil
        lastSatisfied = nil
        lock.unlock()
        existing?.cancel()
    }

    /// Deterministic state-transition handler used by both `NWPathMonitor` and unit tests.
    /// Fires the callback only on an explicit `false -> true` transition.
    public func processPathSatisfaction(_ isSatisfied: Bool) {
        var callback: (@Sendable () -> Void)?
        lock.lock()
        let previous = lastSatisfied
        lastSatisfied = isSatisfied
        if previous == false && isSatisfied {
            callback = onNetworkRegained
        }
        lock.unlock()
        callback?()
    }

    /// Allows unit tests to bind a callback without starting a live `NWPathMonitor`.
    public func setCallbackForTesting(_ handler: (@Sendable () -> Void)?) {
        lock.lock()
        onNetworkRegained = handler
        lastSatisfied = nil
        lock.unlock()
    }
}
