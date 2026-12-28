import Foundation
import BackgroundTasks
import SubsTrackerShared

/// Manages BGAppRefreshTask registration and scheduling for best-effort local reminder renewal.
/// Guarantees single completion and cancellation on expiration.
public final class BackgroundRefreshManager: @unchecked Sendable {
    private let taskIdentifier: String
    private let lock = NSLock()
    private var registered = false

    public init(taskIdentifier: String = AppIdentity.current.bgTaskIdentifier) {
        self.taskIdentifier = taskIdentifier
    }

    public func register(handler: @escaping @Sendable () async -> Bool) {
        lock.lock()
        guard !registered else {
            lock.unlock()
            return
        }
        registered = true
        lock.unlock()

        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { [weak self] task in
            guard let self, let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleRefresh(refreshTask, work: handler)
        }
    }

    private func handleRefresh(_ task: BGAppRefreshTask, work: @escaping @Sendable () async -> Bool) {
        scheduleNextRefresh()

        final class CompletionGuard: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            private let task: BGAppRefreshTask

            init(task: BGAppRefreshTask) { self.task = task }

            func finish(success: Bool) {
                lock.lock()
                guard !done else {
                    lock.unlock()
                    return
                }
                done = true
                lock.unlock()
                task.setTaskCompleted(success: success)
            }
        }

        let completion = CompletionGuard(task: task)
        let job = Task {
            let ok = await work()
            if !Task.isCancelled {
                completion.finish(success: ok)
            }
        }
        task.expirationHandler = {
            job.cancel()
            completion.finish(success: false)
        }
    }

    public func scheduleNextRefresh(afterInterval seconds: TimeInterval = 4 * 3600) {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: max(900, seconds))
        try? BGTaskScheduler.shared.submit(request)
    }
}
