import Foundation
import BackgroundTasks
import SubsTrackerShared

public protocol BackgroundRefreshTaskHandle: AnyObject, Sendable {
    var expirationHandler: (() -> Void)? { get set }
    func setTaskCompleted(success: Bool)
}

public protocol BackgroundTaskScheduling: AnyObject, Sendable {
    func register(
        identifier: String,
        handler: @escaping @Sendable (BackgroundRefreshTaskHandle) -> Void
    ) -> Bool
    func submitRefresh(identifier: String, earliestBeginDate: Date) throws
    func cancel(identifier: String)
}

private final class SystemTaskHandle: BackgroundRefreshTaskHandle, @unchecked Sendable {
    private let task: BGAppRefreshTask

    init(_ task: BGAppRefreshTask) {
        self.task = task
    }

    var expirationHandler: (() -> Void)? {
        get { task.expirationHandler }
        set { task.expirationHandler = newValue }
    }

    func setTaskCompleted(success: Bool) {
        task.setTaskCompleted(success: success)
    }
}

public final class SystemBackgroundTaskScheduler: BackgroundTaskScheduling, @unchecked Sendable {
    public init() {}

    public func register(
        identifier: String,
        handler: @escaping @Sendable (BackgroundRefreshTaskHandle) -> Void
    ) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handler(SystemTaskHandle(refreshTask))
        }
    }

    public func submitRefresh(identifier: String, earliestBeginDate: Date) throws {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = earliestBeginDate
        try BGTaskScheduler.shared.submit(request)
    }

    public func cancel(identifier: String) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}

public final class InMemoryBackgroundTaskHandle: BackgroundRefreshTaskHandle, @unchecked Sendable {
    private let lock = NSLock()
    private var _expirationHandler: (() -> Void)?
    public private(set) var completedResults: [Bool] = []

    public init() {}

    public var expirationHandler: (() -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _expirationHandler
        }
        set {
            lock.lock()
            _expirationHandler = newValue
            lock.unlock()
        }
    }

    public func setTaskCompleted(success: Bool) {
        lock.lock()
        completedResults.append(success)
        lock.unlock()
    }

    public func triggerExpiration() {
        let handler = expirationHandler
        handler?()
    }
}

public final class InMemoryBackgroundTaskScheduler: BackgroundTaskScheduling, @unchecked Sendable {
    private let lock = NSLock()
    public var shouldRegisterSucceed = true
    public var submitError: Error?

    public private(set) var registeredIdentifiers: [String] = []
    public private(set) var submittedRequests: [(identifier: String, earliestBeginDate: Date)] = []
    public private(set) var cancelledIdentifiers: [String] = []
    private var handlers: [String: @Sendable (BackgroundRefreshTaskHandle) -> Void] = [:]

    public init() {}

    public func register(
        identifier: String,
        handler: @escaping @Sendable (BackgroundRefreshTaskHandle) -> Void
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        registeredIdentifiers.append(identifier)
        guard shouldRegisterSucceed else { return false }
        handlers[identifier] = handler
        return true
    }

    public func submitRefresh(identifier: String, earliestBeginDate: Date) throws {
        lock.lock()
        defer { lock.unlock() }
        if let submitError { throw submitError }
        submittedRequests.append((identifier, earliestBeginDate))
    }

    public func cancel(identifier: String) {
        lock.lock()
        cancelledIdentifiers.append(identifier)
        lock.unlock()
    }

    @discardableResult
    public func fireTask(identifier: String) -> InMemoryBackgroundTaskHandle? {
        lock.lock()
        let handler = handlers[identifier]
        lock.unlock()
        guard let handler else { return nil }
        let handle = InMemoryBackgroundTaskHandle()
        handler(handle)
        return handle
    }
}

/// Manages BGAppRefreshTask registration, scheduling, cancellation, and error reporting.
/// Guarantees single completion and cancellation on expiration.
/// Note: `lastAcceptedEarliestDate` only records that the OS accepted the request — not guaranteed wake time.
public final class BackgroundRefreshManager: @unchecked Sendable {
    public let taskIdentifier: String
    private let scheduler: BackgroundTaskScheduling
    private let lock = NSLock()

    private var _isRegistered = false
    private var _lastRegistrationError: String?
    private var _lastSubmitError: String?
    private var _lastAcceptedEarliestDate: Date?

    public init(
        taskIdentifier: String = AppIdentity.current.bgTaskIdentifier,
        scheduler: BackgroundTaskScheduling = SystemBackgroundTaskScheduler()
    ) {
        self.taskIdentifier = taskIdentifier
        self.scheduler = scheduler
    }

    public var isRegistered: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isRegistered
    }

    public var lastRegistrationError: String? {
        lock.lock()
        defer { lock.unlock() }
        return _lastRegistrationError
    }

    public var lastSubmitError: String? {
        lock.lock()
        defer { lock.unlock() }
        return _lastSubmitError
    }

    public var lastAcceptedEarliestDate: Date? {
        lock.lock()
        defer { lock.unlock() }
        return _lastAcceptedEarliestDate
    }

    @discardableResult
    public func register(handler: @escaping @Sendable () async -> Bool) -> Bool {
        lock.lock()
        if _isRegistered {
            lock.unlock()
            return true
        }
        lock.unlock()

        let ok = scheduler.register(identifier: taskIdentifier) { [weak self] task in
            guard let self else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleRefresh(task, work: handler)
        }

        lock.lock()
        _isRegistered = ok
        _lastRegistrationError = ok ? nil : "系统未能注册后台续排任务（\(taskIdentifier)）"
        lock.unlock()
        return ok
    }

    private func handleRefresh(_ task: BackgroundRefreshTaskHandle, work: @escaping @Sendable () async -> Bool) {
        final class CompletionGuard: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            private let task: BackgroundRefreshTaskHandle

            init(task: BackgroundRefreshTaskHandle) { self.task = task }

            var isDone: Bool {
                lock.lock()
                defer { lock.unlock() }
                return done
            }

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
            if !Task.isCancelled && !completion.isDone {
                completion.finish(success: ok)
            }
        }
        task.expirationHandler = {
            job.cancel()
            completion.finish(success: false)
        }
    }

    @discardableResult
    public func scheduleNextRefresh(afterInterval seconds: TimeInterval = 4 * 3600, now: Date = Date()) -> Bool {
        let earliest = now.addingTimeInterval(max(900, seconds))
        do {
            try scheduler.submitRefresh(identifier: taskIdentifier, earliestBeginDate: earliest)
            lock.lock()
            _lastAcceptedEarliestDate = earliest
            _lastSubmitError = nil
            lock.unlock()
            return true
        } catch {
            lock.lock()
            _lastSubmitError = "系统暂未接受后台续排请求：\(error.localizedDescription)"
            lock.unlock()
            return false
        }
    }

    public func cancelPendingRefresh() {
        scheduler.cancel(identifier: taskIdentifier)
        lock.lock()
        _lastAcceptedEarliestDate = nil
        lock.unlock()
    }
}
