import Foundation
import WidgetKit
import SubsTrackerShared

public final class WidgetWriter: WidgetClearing, @unchecked Sendable {
    private let appGroupID: String
    private let userDefaultsProvider: @Sendable () -> UserDefaults?

    public init(
        appGroupID: String = AppIdentity.current.appGroupID,
        userDefaultsProvider: @escaping @Sendable () -> UserDefaults? = { nil }
    ) {
        self.appGroupID = appGroupID
        self.userDefaultsProvider = userDefaultsProvider
    }

    private func store() -> UserDefaults? {
        if let custom = userDefaultsProvider() { return custom }
        return UserDefaults(suiteName: appGroupID)
    }

    public func write(payload: WidgetSnapshotPayload) {
        guard let defaults = store(), let raw = try? payload.encodeJSON() else { return }
        defaults.set(raw, forKey: WidgetSnapshotPayload.storageKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    public func clearSnapshot() async {
        guard let defaults = store() else { return }
        defaults.removeObject(forKey: WidgetSnapshotPayload.storageKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
