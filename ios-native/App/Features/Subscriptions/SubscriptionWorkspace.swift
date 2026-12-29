import SwiftUI
import SubsTrackerCore

struct SubscriptionWorkspace: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
        if horizontalSizeClass == .regular {
            splitWorkspace
        } else {
            compactWorkspace
        }
    }

    private var compactWorkspace: some View {
        LegacyNavigationHost(path: $router.subscriptionPath) {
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
                    router.selectedSubscriptionID = sub.id
                    router.subscriptionPath.append(.subscriptionDetail(id: sub.id))
                },
                onOpenServerPicker: { router.isShowingServerPicker = true },
                hiddenTabs: hiddenTabs,
                onOpenHiddenTab: { tab in router.selectedTab = tab }
            )
        } destination: { route in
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
                        router.subscriptionPath.removeAll()
                    },
                    onDeleted: {
                        router.selectedSubscriptionID = nil
                        router.subscriptionPath.removeAll()
                    },
                    onCloned: { cloned in
                        router.selectedSubscriptionID = cloned.id
                        router.subscriptionPath = [.subscriptionDetail(id: cloned.id)]
                    },
                    onSyncDeviceReminders: onSyncDeviceReminders
                )
            case .localNotifySettings:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var splitWorkspace: some View {
        if #available(iOS 16.0, *) {
            SplitViewContainer {
                SubscriptionList(
                    bootstrapStore: bootstrapStore,
                    activeProfile: activeProfile,
                    stamp: stamp,
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    unknownWriteTracker: unknownWriteTracker,
                    nowProvider: nowProvider,
                    selectedID: router.selectedSubscriptionID,
                    onSelect: { sub in
                        router.selectedSubscriptionID = sub.id
                    },
                    onOpenServerPicker: { router.isShowingServerPicker = true },
                    hiddenTabs: [],
                    onOpenHiddenTab: { tab in router.selectedTab = tab }
                )
            } detail: {
                if let id = router.selectedSubscriptionID {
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
                        onDeleted: {
                            router.selectedSubscriptionID = nil
                        },
                        onCloned: { cloned in
                            router.selectedSubscriptionID = cloned.id
                        },
                        onSyncDeviceReminders: onSyncDeviceReminders
                    )
                    .id("\(stamp?.serverID ?? ""):\(stamp?.epoch ?? 0):\(id)")
                } else {
                    EmptyStateView(
                        systemImage: "sidebar.left",
                        title: "选择一项订阅",
                        description: "在左侧列表中点选任意订阅查看详情。"
                    )
                }
            }
        } else {
            NavigationView {
                SubscriptionList(
                    bootstrapStore: bootstrapStore,
                    activeProfile: activeProfile,
                    stamp: stamp,
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    unknownWriteTracker: unknownWriteTracker,
                    nowProvider: nowProvider,
                    selectedID: router.selectedSubscriptionID,
                    onSelect: { sub in
                        router.selectedSubscriptionID = sub.id
                    },
                    onOpenServerPicker: { router.isShowingServerPicker = true },
                    hiddenTabs: [],
                    onOpenHiddenTab: { tab in router.selectedTab = tab }
                )
                if let id = router.selectedSubscriptionID {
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
                        onDeleted: {
                            router.selectedSubscriptionID = nil
                        },
                        onCloned: { cloned in
                            router.selectedSubscriptionID = cloned.id
                        },
                        onSyncDeviceReminders: onSyncDeviceReminders
                    )
                    .id("\(stamp?.serverID ?? ""):\(stamp?.epoch ?? 0):\(id)")
                } else {
                    EmptyStateView(
                        systemImage: "sidebar.left",
                        title: "选择一项订阅",
                        description: "在左侧列表中点选任意订阅查看详情。"
                    )
                }
            }
            .navigationViewStyle(.columns)
        }
    }
}

@available(iOS 16.0, *)
private struct SplitViewContainer<Sidebar: View, Detail: View>: View {
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar()
        } detail: {
            detail()
        }
    }
}
