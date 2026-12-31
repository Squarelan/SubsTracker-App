import SwiftUI
import SubsTrackerCore

/// Compact-stack subscription workspace used in `.singleStack` (iPhone & narrow iPad windows).
/// On wide `.twoColumn` / `.threeColumn` windows, `AppRoot` hosts `SubscriptionList` and
/// `SubscriptionDetail` directly inside the single top-level `NavigationSplitView`.
struct SubscriptionWorkspace: View {
    @ObservedObject var bootstrapStore: BootstrapStore
    @ObservedObject var router: SceneRouter

    let activeProfile: ServerProfile?
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let snapshotStore: SnapshotStore
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let nowProvider: @Sendable () -> Date
    var hiddenTabs: [TabID] = []
    var onSyncDeviceReminders: (() async -> ReconcileSummary?)? = nil

    private var timezone: String {
        bootstrapStore.data?.timezone ?? "Asia/Shanghai"
    }

    private func lookupSubscription(_ id: String) -> Subscription? {
        bootstrapStore.data?.subscriptions.first(where: { $0.id == id })
    }

    var body: some View {
        NavigationStack(path: $router.subscriptionPath) {
            SubscriptionList(
                bootstrapStore: bootstrapStore,
                activeProfile: activeProfile,
                stamp: stamp,
                coordinator: coordinator,
                snapshotStore: snapshotStore,
                unknownWriteTracker: unknownWriteTracker,
                nowProvider: nowProvider,
                selectedID: nil,
                onSelect: { sub in
                    router.selectSubscription(sub.id, in: .singleStack)
                },
                onOpenServerPicker: { router.isShowingServerPicker = true },
                hiddenTabs: hiddenTabs,
                onOpenHiddenTab: { tab in router.selectedTab = tab },
                onDeletedSubscription: { deletedID in
                    if router.selectedSubscriptionID == deletedID {
                        router.selectedSubscriptionID = nil
                    }
                }
            )
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .subscriptionDetail(let id):
                    SubscriptionDetail(
                        subscriptionID: id,
                        fallback: lookupSubscription(id),
                        timezone: timezone,
                        stamp: stamp,
                        coordinator: coordinator,
                        bootstrapStore: bootstrapStore,
                        snapshotStore: snapshotStore,
                        unknownWriteTracker: unknownWriteTracker,
                        nowProvider: nowProvider,
                        onReturnToList: {
                            router.didPopCompactSubscriptionDetail()
                        },
                        onDeleted: {
                            router.didPopCompactSubscriptionDetail()
                        },
                        onCloned: { cloned in
                            router.selectSubscription(cloned.id, in: .singleStack)
                        },
                        onSyncDeviceReminders: onSyncDeviceReminders
                    )
                case .localNotifySettings:
                    EmptyView()
                }
            }
        }
        .onChange(of: router.subscriptionPath) { _, nextPath in
            if nextPath.isEmpty && router.lastColumnMode == .singleStack && router.selectedSubscriptionID != nil {
                // User swiped back or tapped system back button in compact stack:
                // clear selection while preserving listScrollAnchorID so expanding never resurrects it.
                router.didPopCompactSubscriptionDetail()
            }
        }
    }
}
