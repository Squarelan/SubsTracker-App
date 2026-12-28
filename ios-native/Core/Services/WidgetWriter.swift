import Foundation
import WidgetKit
import SubsTrackerShared

public final class WidgetWriter: WidgetClearing, @unchecked Sendable {
    private let appGroupID: String
    private let userDefaultsProvider: @Sendable () -> UserDefaults?
    private let lock = NSLock()
    private var _lastSyncDate: Date?
    private var _lastItemCount: Int = 0
    private var _lastWasRedacted: Bool = false

    public init(
        appGroupID: String = AppIdentity.current.appGroupID,
        userDefaultsProvider: @escaping @Sendable () -> UserDefaults? = { nil }
    ) {
        self.appGroupID = appGroupID
        self.userDefaultsProvider = userDefaultsProvider
    }

    public var isAppGroupAvailable: Bool {
        if userDefaultsProvider() != nil { return true }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    public var lastSyncDate: Date? {
        lock.lock()
        defer { lock.unlock() }
        return _lastSyncDate
    }

    public var lastItemCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _lastItemCount
    }

    public var lastWasRedacted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _lastWasRedacted
    }

    private func store() -> UserDefaults? {
        if let custom = userDefaultsProvider() { return custom }
        return UserDefaults(suiteName: appGroupID)
    }

    @discardableResult
    public func sync(
        bootstrap: BootstrapData,
        dashboard: DashboardStats? = nil,
        now: Date = Date(),
        serverID: String?,
        serverName: String?,
        isLocked: Bool,
        urlScheme: String = AppIdentity.current.urlScheme
    ) -> Bool {
        guard isAppGroupAvailable else { return false }
        let payload = WidgetSnapshotBuilder.build(
            bootstrap: bootstrap,
            dashboard: dashboard,
            now: now,
            serverID: serverID,
            serverName: serverName,
            isLocked: isLocked,
            urlScheme: urlScheme
        )
        write(payload: payload)
        lock.lock()
        _lastSyncDate = now
        _lastItemCount = payload.upcomingItems.count
        _lastWasRedacted = isLocked
        lock.unlock()
        return true
    }

    private func reloadWidgetsIfLive() {
        guard userDefaultsProvider() == nil else { return }
        DispatchQueue.global(qos: .utility).async {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    public func write(payload: WidgetSnapshotPayload) {
        guard let defaults = store(), let raw = try? payload.encodeJSON() else { return }
        defaults.set(raw, forKey: WidgetSnapshotPayload.storageKey)
        reloadWidgetsIfLive()
    }

    public func clearSnapshot() async {
        lock.lock()
        _lastSyncDate = nil
        _lastItemCount = 0
        _lastWasRedacted = false
        lock.unlock()
        guard let defaults = store() else { return }
        defaults.removeObject(forKey: WidgetSnapshotPayload.storageKey)
        reloadWidgetsIfLive()
    }
}
