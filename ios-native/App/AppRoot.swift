import SwiftUI
import UIKit
import SubsTrackerCore
import SubsTrackerShared

struct AppRoot: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.sizeCategory) private var sizeCategory
    @ObservedObject var deps: AppDependencies
    @ObservedObject var lockController: AppLockController

    @StateObject private var router = SceneRouter()
    @StateObject private var bootstrapStore = BootstrapStore()
    @StateObject private var dashboardStore = DashboardStore()
    @StateObject private var logsStore = LogsStore()
    @StateObject private var settingsState = SettingsSessionState()

    @State private var sessionStatus: SessionStatus = .loading(errorMessage: nil)
    @State private var profiles: [ServerProfile] = []
    @State private var pendingSwitchServerID: String?
    @State private var previousAuthenticatedServerID: String?
    @State private var wantsPrimarySidebar = true
    @State private var sceneID = UUID()

    private var activeProfile: ServerProfile? {
        if case .authenticated(let profile, _) = sessionStatus { return profile }
        return nil
    }

    private var activeStamp: SessionStamp? {
        if case .authenticated(_, let stamp) = sessionStatus { return stamp }
        return nil
    }

    private var isAuthenticated: Bool {
        if case .authenticated = sessionStatus { return true }
        return false
    }

    private var acceptedSchemes: Set<String> {
        let current = AppIdentity.current.urlScheme.lowercased()
        return [current, AppIdentity.productionURLScheme, "substracker-preview"]
    }

    private var isAccessibilityCategory: Bool {
        sizeCategory >= .accessibilityMedium
    }

    var body: some View {
        GeometryReader { geo in
            let effectiveWidth = (deps.isUITestFixture ? deps.debugWindowWidthOverride : nil) ?? geo.size.width
            let layout = WorkspaceLayout.resolve(
                windowWidth: effectiveWidth,
                windowHeight: geo.size.height,
                safeAreaLeading: deps.debugWindowWidthOverride != nil ? 0 : geo.safeAreaInsets.leading,
                safeAreaTrailing: deps.debugWindowWidthOverride != nil ? 0 : geo.safeAreaInsets.trailing,
                isAccessibilityCategory: isAccessibilityCategory
            )

            VStack(spacing: 0) {
                if deps.isUITestFixture && deps.showWidthControlsForUITest {
                    uiTestWidthControls(currentMode: layout.columnMode)
                }

                rootContent(layout: layout)
                    .frame(
                        maxWidth: deps.debugWindowWidthOverride != nil ? effectiveWidth : .infinity,
                        maxHeight: .infinity
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(Color(.systemGroupedBackground))
            .environment(\.workspaceLayoutMetrics, layout)
            .environment(\.isAppLocked, deps.lockController.isLocked)
            .environmentObject(deps.iconStore)
            .onAppear {
                if router.lastColumnMode != layout.columnMode {
                    router.lastColumnMode = layout.columnMode
                    wantsPrimarySidebar = layout.showsPrimarySidebarByDefault
                }
                if scenePhase == .active {
                    deps.lockController.handleScenePhase(
                        .active,
                        sceneID: sceneID,
                        isAuthenticated: isAuthenticated,
                        lockEnabled: deps.biometricLockEnabled,
                        now: Date()
                    )
                    triggerAutomaticUnlockIfNeeded(sceneIsActive: true)
                }
            }
            .onChange(of: activeStamp) { _, _ in
                triggerAutomaticUnlockIfNeeded(sceneIsActive: scenePhase == .active || lockController.isSceneActive(sceneID))
            }
            .onChange(of: layout.columnMode) { _, nextMode in
                let prev = router.lastColumnMode
                router.handleLayoutTransition(from: prev, to: nextMode)
                wantsPrimarySidebar = nextMode == .threeColumn
            }
            .background(
                PrivacyLockWindowBridge(
                    lockController: deps.lockController,
                    sceneID: sceneID,
                    forcedDarkMode: deps.forcedDarkMode,
                    preferredColorScheme: deps.forcedDarkMode ? .dark : deps.navPrefs.themeMode.colorScheme,
                    onUnlock: triggerUnlock,
                    onLogoutConfirmed: logoutWhileLocked
                )
            )
            .onChange(of: deps.biometricLockEnabled) { _, locked in
                Task {
                    if let profile = activeProfile,
                       let stamp = activeStamp,
                       let data = bootstrapStore.data {
                        _ = await deps.syncDeviceRemindersAndWidget(
                            bootstrap: data,
                            serverID: profile.id,
                            serverName: profile.name,
                            stamp: stamp
                        )
                    } else if locked {
                        deps.widgetWriter.write(
                            payload: WidgetSnapshotPayload(
                                schemaVersion: 1,
                                updatedAt: ISO8601DateFormatter().string(from: deps.nowProvider()),
                                timezone: "Asia/Shanghai",
                                currencySymbol: "¥",
                                monthlyRecurring: 0,
                                monthlyPaid: 0,
                                activeCount: 0,
                                expiringSoonCount: 0,
                                isPrivate: true,
                                upcomingItems: []
                            )
                        )
                    }
                }
            }
            .task {
                if !deps.isUITestFixture {
                    let coordinator = deps.coordinator
                    let iconStore = deps.iconStore
                    let bootStore = bootstrapStore
                    deps.networkRecoveryMonitor.start {
                        Task { @MainActor in
                            guard case .authenticated(_, let stamp) = await coordinator.currentStatus(),
                                  bootStore.data?.supportsSubscriptionIcons == true else {
                                return
                            }
                            let summary = await iconStore.flushPending(
                                stamp: stamp,
                                coordinator: coordinator,
                                supportsRemote: true
                            )
                            if summary.applied > 0 {
                                deps.notifyDataMutated()
                            }
                        }
                    }
                }
                // updates() yields the current value immediately. Subscribe after restoring
                // so a buffered .loading value cannot invalidate the cold-launch lock.
                await deps.performStartupSequenceOnce()
                let stream = await deps.coordinator.updates()
                for await next in stream {
                    await applySessionStatus(next)
                }
            }
            .onDisappear {
                deps.networkRecoveryMonitor.stop()
            }
            .onOpenURL { url in
                deps.enqueueExternalDeepLink(url, acceptedSchemes: acceptedSchemes)
                consumePendingDeepLinkIfReady(columnMode: layout.columnMode)
            }
            .onReceive(NotificationCenter.default.publisher(for: .subsTrackerOpenDeepLink)) { note in
                guard let url = note.object as? URL else { return }
                deps.enqueueExternalDeepLink(url, acceptedSchemes: acceptedSchemes)
                consumePendingDeepLinkIfReady(columnMode: layout.columnMode)
            }
            .onChange(of: bootstrapStore.dataVersion) { _, _ in
                guard let profile = activeProfile,
                      let stamp = activeStamp,
                      let data = bootstrapStore.data else { return }
                Task {
                    _ = await deps.syncDeviceRemindersAndWidget(
                        bootstrap: data,
                        serverID: profile.id,
                        serverName: profile.name,
                        stamp: stamp
                    )
                    if data.supportsSubscriptionIcons {
                        let summary = await deps.iconStore.flushPending(
                            stamp: stamp,
                            coordinator: deps.coordinator,
                            supportsRemote: true
                        )
                        if summary.applied > 0 {
                            deps.notifyDataMutated()
                        }
                    }
                }
            }
            .onChange(of: deps.mutationVersion) { _, _ in
                guard activeStamp != nil else { return }
                bootstrapStore.refresh(
                    coordinator: deps.coordinator,
                    snapshotStore: deps.snapshotStore,
                    nowProvider: deps.nowProvider
                )
            }
            .onChange(of: scenePhase) { _, phase in
                let mapped: AppScenePhase
                switch phase {
                case .active: mapped = .active
                case .inactive: mapped = .inactive
                case .background: mapped = .background
                @unknown default: mapped = .inactive
                }
                deps.lockController.handleScenePhase(
                    mapped,
                    sceneID: sceneID,
                    isAuthenticated: isAuthenticated,
                    lockEnabled: deps.biometricLockEnabled,
                    now: Date()
                )
                if mapped == .active {
                    triggerAutomaticUnlockIfNeeded(sceneIsActive: true)
                    if deps.pendingMigrationRetry {
                        Task {
                            await deps.retryDeferredMigrationIfNeeded(lockController: deps.lockController)
                        }
                    }
                    if let stamp = activeStamp,
                       bootstrapStore.data?.supportsSubscriptionIcons == true {
                        Task {
                            let summary = await deps.iconStore.flushPending(
                                stamp: stamp,
                                coordinator: deps.coordinator,
                                supportsRemote: true
                            )
                            if summary.applied > 0 {
                                deps.notifyDataMutated()
                            }
                        }
                    }
                    consumePendingDeepLinkIfReady(columnMode: layout.columnMode)
                } else if mapped == .background && isAuthenticated {
                    Task {
                        await deps.scheduleBackgroundRefreshIfEligible()
                    }
                }
            }
            .alert(
                crossServerAlertTitle,
                isPresented: Binding(
                    get: { router.crossServerPrompt != nil },
                    set: { if !$0 { router.crossServerPrompt = nil } }
                ),
                presenting: router.crossServerPrompt
            ) { target in
                if let serverID = target.serverID,
                   let destProfile = profiles.first(where: { $0.id == serverID }) {
                    Button("取消", role: .cancel) {
                        router.crossServerPrompt = nil
                        deps.pendingIntents.cancelPendingTarget()
                    }
                    Button("切换并打开") {
                        deps.pendingIntents.retainAfterSwitchConfirmation(
                            target,
                            expectedServerID: destProfile.id,
                            now: deps.nowProvider()
                        )
                        pendingSwitchServerID = destProfile.id
                        router.crossServerPrompt = nil
                        Task {
                            await deps.coordinator.switchServer(to: destProfile)
                        }
                    }
                } else {
                    Button("关闭", role: .cancel) {
                        router.crossServerPrompt = nil
                        deps.pendingIntents.cancelPendingTarget()
                    }
                }
            } message: { target in
                if let serverID = target.serverID,
                   let dest = profiles.first(where: { $0.id == serverID }) {
                    Text("此链接属于「\(dest.name)」，是否切换实例？")
                } else {
                    Text("链接指向未知实例，已取消跳转以避免误指同名订阅。")
                }
            }
            .sheet(isPresented: Binding(
                get: { router.isShowingServerPicker && !layout.usesSplitShell },
                set: { router.isShowingServerPicker = $0 }
            )) {
                serverPickerContent
            }
            .preferredColorScheme(deps.forcedDarkMode ? .dark : deps.navPrefs.themeMode.colorScheme)
            .tint(deps.navPrefs.palette.color)
            .onChange(of: deps.navPrefs.tabs) { _, _ in
                if !deps.navPrefs.isVisible(tabID: router.selectedTab.rawValue) {
                    router.selectedTab = .subscriptions
                }
            }
        }
    }

    private func uiTestWidthControls(currentMode: WorkspaceColumnMode) -> some View {
        HStack(spacing: 8) {
            Text("模式：\(currentMode.rawValue)")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("debug_layout_mode_label")
            Spacer()
            Button("390") { deps.debugWindowWidthOverride = 390 }
                .accessibilityIdentifier("debug_width_390")
            Button("768") { deps.debugWindowWidthOverride = 768 }
                .accessibilityIdentifier("debug_width_768")
            Button("1194") { deps.debugWindowWidthOverride = 1194 }
                .accessibilityIdentifier("debug_width_1194")
            Button("自动") { deps.debugWindowWidthOverride = nil }
                .accessibilityIdentifier("debug_width_auto")
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
    }

    private var serverPickerContent: some View {
        ServerPicker(
            initialProfiles: profiles,
            activeProfile: activeProfile,
            coordinator: deps.coordinator,
            onSessionChanged: {
                Task {
                    profiles = await deps.coordinator.currentProfiles()
                }
            }
        )
    }

    private var crossServerAlertTitle: String {
        if let serverID = router.crossServerPrompt?.serverID,
           profiles.contains(where: { $0.id == serverID }) {
            return "切换实例并打开链接？"
        }
        return "无法打开链接"
    }

    @ViewBuilder
    private func rootContent(layout: WorkspaceLayoutMetrics) -> some View {
        switch sessionStatus {
        case .loading(let error):
            StartupView(
                errorMessage: error,
                onRetry: { Task { await deps.coordinator.restoreSession() } },
                onFallbackToLogin: { Task { await deps.coordinator.fallbackToLogin() } }
            )
        case .unauthenticated(let error):
            loginNavigation(initialError: error)
        case .authenticated(let profile, let stamp):
            if lockController.requiresColdUnlock {
                // Keep content hidden while PrivacyLockWindowBridge hosts the single authoritative LockScreen.
                Color(.systemBackground)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            } else if layout.usesSplitShell {
                adaptiveSplitShell(profile: profile, stamp: stamp, layout: layout)
            } else {
                compactTabShell(profile: profile, stamp: stamp)
            }
        }
    }

    private func compactTabShell(profile: ServerProfile, stamp: SessionStamp) -> some View {
        TabView(selection: $router.selectedTab) {
            ForEach(deps.navPrefs.visibleTabs) { tabItem in
                if let tab = TabID(rawValue: tabItem.id) {
                    compactTabContent(for: tab, profile: profile, stamp: stamp)
                        .tabItem {
                            Label(tabItem.title, systemImage: tab.systemImage)
                        }
                        .tag(tab)
                }
            }
        }
        .environment(\.horizontalSizeClass, .compact)
    }

    @ViewBuilder
    private func adaptiveSplitShell(
        profile: ServerProfile,
        stamp: SessionStamp,
        layout: WorkspaceLayoutMetrics
    ) -> some View {
        let usesMiddleColumn = router.selectedTab != .dashboard
        AdaptiveSplitHost(
            showsPrimarySidebar: $wantsPrimarySidebar,
            usesMiddleColumn: usesMiddleColumn
        ) {
            sidebarColumn(profile: profile, layout: layout)
        } content: {
            splitContentColumn(profile: profile, stamp: stamp, layout: layout)
        } detail: {
            splitDetailColumn(profile: profile, stamp: stamp, layout: layout)
        }
    }

    private func sidebarColumn(profile: ServerProfile, layout: WorkspaceLayoutMetrics) -> some View {
        List {
            Section("工作区") {
                ForEach(deps.navPrefs.visibleTabs) { tabItem in
                    if let tab = TabID(rawValue: tabItem.id) {
                        Button {
                            router.selectedTab = tab
                        } label: {
                            Label(tabItem.title, systemImage: tab.systemImage)
                                .foregroundStyle(router.selectedTab == tab ? Color.accentColor : .primary)
                                .font(router.selectedTab == tab ? .body.weight(.semibold) : .body)
                        }
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.accentColor.opacity(router.selectedTab == tab ? 0.14 : 0))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                        )
                        .accessibilityAddTraits(router.selectedTab == tab ? .isSelected : [])
                        .accessibilityIdentifier("sidebar_tab_\(tab.rawValue)")
                        .hoverEffect(.highlight)
                    }
                }
            }

            Section("当前实例") {
                Button {
                    router.isShowingServerPicker = true
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        Label(name.isEmpty ? profile.hostDisplay : name, systemImage: "server.rack")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if !name.isEmpty && name.caseInsensitiveCompare(profile.hostDisplay) != .orderedSame {
                            Text(profile.hostDisplay)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .popover(
                    isPresented: Binding(
                        get: { router.isShowingServerPicker && layout.usesSplitShell },
                        set: { router.isShowingServerPicker = $0 }
                    )
                ) {
                    serverPickerContent
                        .frame(minWidth: 340, minHeight: 320)
                }
                .accessibilityIdentifier("sidebar_server_picker_button")
                .hoverEffect(.highlight)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("SubsTracker")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func splitContentColumn(
        profile: ServerProfile,
        stamp: SessionStamp,
        layout: WorkspaceLayoutMetrics
    ) -> some View {
        switch router.selectedTab {
        case .subscriptions:
            SubscriptionList(
                bootstrapStore: bootstrapStore,
                activeProfile: profile,
                stamp: stamp,
                coordinator: deps.coordinator,
                snapshotStore: deps.snapshotStore,
                unknownWriteTracker: deps.unknownWriteTracker,
                nowProvider: deps.nowProvider,
                selectedID: router.selectedSubscriptionID,
                onSelect: { sub in
                    router.selectSubscription(sub.id, in: layout.columnMode)
                },
                onOpenServerPicker: { router.isShowingServerPicker = true },
                isEmbeddedInSplit: true,
                hiddenTabs: [],
                onOpenHiddenTab: { tab in router.selectedTab = tab },
                onDataMutated: { deps.notifyDataMutated() },
                onDeletedSubscription: { deletedID in
                    if router.selectedSubscriptionID == deletedID {
                        router.selectedSubscriptionID = nil
                    }
                    deps.notifyDataMutated()
                }
            )
        case .settings:
            SettingsSplitContentColumn(
                deps: deps,
                bootstrapStore: bootstrapStore,
                router: router,
                state: settingsState,
                activeProfile: profile,
                activeStamp: stamp,
                onLogoutConfirmed: handleLogoutConfirmed
            )
        case .dashboard:
            EmptyStateView(
                systemImage: "chart.bar",
                title: "仪表盘",
                description: "右侧展示财务与到期概览。"
            )
            .navigationTitle("仪表盘")
            .navigationBarTitleDisplayMode(.inline)
        case .logs:
            LogsSplitContentColumn(
                logsStore: logsStore,
                bootstrapStore: bootstrapStore,
                router: router,
                stamp: stamp,
                coordinator: deps.coordinator
            )
        }
    }

    @ViewBuilder
    private func splitDetailColumn(
        profile: ServerProfile,
        stamp: SessionStamp,
        layout: WorkspaceLayoutMetrics
    ) -> some View {
        switch router.selectedTab {
        case .subscriptions:
            if let id = router.selectedSubscriptionID {
                let allSubs = bootstrapStore.data?.subscriptions ?? []
                let selectedSub = allSubs.first(where: { $0.id == id })
                let isFilteredOut = isSubscriptionHiddenByCurrentFilter(selectedSub)
                SubscriptionDetail(
                    subscriptionID: id,
                    fallback: selectedSub,
                    timezone: bootstrapStore.data?.timezone ?? "Asia/Shanghai",
                    stamp: stamp,
                    coordinator: deps.coordinator,
                    bootstrapStore: bootstrapStore,
                    snapshotStore: deps.snapshotStore,
                    unknownWriteTracker: deps.unknownWriteTracker,
                    nowProvider: deps.nowProvider,
                    onDeleted: {
                        router.selectedSubscriptionID = nil
                        deps.notifyDataMutated()
                    },
                    onCloned: { cloned in
                        router.selectSubscription(cloned.id, in: layout.columnMode)
                        deps.notifyDataMutated()
                    },
                    onSyncDeviceReminders: {
                        guard let data = bootstrapStore.data else { return nil }
                        return await deps.syncDeviceRemindersAndWidget(
                            bootstrap: data,
                            serverID: profile.id,
                            serverName: profile.name,
                            stamp: stamp
                        )
                    },
                    isHiddenByFilter: isFilteredOut,
                    onClearFilter: isFilteredOut ? { bootstrapStore.clearFilterAndQuery() } : nil
                )
                .id("\(stamp.serverID):\(stamp.epoch):\(id)")
            } else {
                EmptyStateView(
                    systemImage: "sidebar.left",
                    title: "选择一项订阅",
                    description: "在左侧列表中点选任意订阅查看详情。"
                )
            }
        case .settings:
            SettingsSplitDetailColumn(
                deps: deps,
                bootstrapStore: bootstrapStore,
                router: router,
                state: settingsState,
                activeProfile: profile,
                activeStamp: stamp,
                onLogoutConfirmed: handleLogoutConfirmed,
                onSyncDeviceReminders: {
                    guard let data = bootstrapStore.data else { return nil }
                    return await deps.syncDeviceRemindersAndWidget(
                        bootstrap: data,
                        serverID: profile.id,
                        serverName: profile.name,
                        stamp: stamp
                    )
                }
            )
        case .dashboard:
            DashboardView(
                dashboardStore: dashboardStore,
                bootstrapStore: bootstrapStore,
                activeProfile: profile,
                stamp: stamp,
                coordinator: deps.coordinator,
                snapshotStore: deps.snapshotStore,
                unknownWriteTracker: deps.unknownWriteTracker,
                nowProvider: deps.nowProvider,
                isEmbeddedInSplit: true,
                onSyncDeviceReminders: {
                    guard let data = bootstrapStore.data else { return nil }
                    return await deps.syncDeviceRemindersAndWidget(
                        bootstrap: data,
                        serverID: profile.id,
                        serverName: profile.name,
                        stamp: stamp
                    )
                }
            )
        case .logs:
            LogsSplitDetailColumn(
                bootstrapStore: bootstrapStore,
                logsStore: logsStore,
                router: router
            )
        }
    }

    private func isSubscriptionHiddenByCurrentFilter(_ sub: Subscription?) -> Bool {
        guard let sub else { return false }
        let query = bootstrapStore.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = bootstrapStore.filter
        guard !query.isEmpty || filter.activeExtraCount > 0 || filter.tab != .allActive else {
            return false
        }
        let proj = ListProjectionCache()
        proj.updateIfNeeded(
            dataVersion: bootstrapStore.dataVersion,
            subscriptions: bootstrapStore.data?.subscriptions ?? [],
            serverCategories: bootstrapStore.data?.categories ?? [],
            timezone: bootstrapStore.data?.timezone ?? "Asia/Shanghai",
            filter: filter,
            query: bootstrapStore.searchQuery,
            now: deps.nowProvider()
        )
        return !proj.filteredItems.contains(where: { $0.id == sub.id })
    }

    @ViewBuilder
    private func compactTabContent(for tab: TabID, profile: ServerProfile, stamp: SessionStamp) -> some View {
        switch tab {
        case .subscriptions:
            SubscriptionWorkspace(
                bootstrapStore: bootstrapStore,
                router: router,
                activeProfile: profile,
                stamp: stamp,
                coordinator: deps.coordinator,
                snapshotStore: deps.snapshotStore,
                unknownWriteTracker: deps.unknownWriteTracker,
                nowProvider: deps.nowProvider,
                hiddenTabs: deps.navPrefs.hiddenTabIDs.compactMap(TabID.init(rawValue:)),
                onSyncDeviceReminders: {
                    guard let data = bootstrapStore.data else { return nil }
                    return await deps.syncDeviceRemindersAndWidget(
                        bootstrap: data,
                        serverID: profile.id,
                        serverName: profile.name,
                        stamp: stamp
                    )
                }
            )
        case .dashboard:
            DashboardView(
                dashboardStore: dashboardStore,
                bootstrapStore: bootstrapStore,
                activeProfile: profile,
                stamp: stamp,
                coordinator: deps.coordinator,
                snapshotStore: deps.snapshotStore,
                unknownWriteTracker: deps.unknownWriteTracker,
                nowProvider: deps.nowProvider,
                isEmbeddedInSplit: false,
                onSyncDeviceReminders: {
                    guard let data = bootstrapStore.data else { return nil }
                    return await deps.syncDeviceRemindersAndWidget(
                        bootstrap: data,
                        serverID: profile.id,
                        serverName: profile.name,
                        stamp: stamp
                    )
                }
            )
        case .logs:
            LogsView(
                logsStore: logsStore,
                bootstrapStore: bootstrapStore,
                stamp: stamp,
                coordinator: deps.coordinator
            )
        case .settings:
            SettingsView(
                deps: deps,
                bootstrapStore: bootstrapStore,
                router: router,
                activeProfile: profile,
                activeStamp: stamp,
                onLogoutConfirmed: handleLogoutConfirmed,
                onSyncDeviceReminders: {
                    guard let data = bootstrapStore.data else { return nil }
                    return await deps.syncDeviceRemindersAndWidget(
                        bootstrap: data,
                        serverID: profile.id,
                        serverName: profile.name,
                        stamp: stamp
                    )
                }
            )
        }
    }

    private func handleLogoutConfirmed() {
        Task {
            deps.pendingIntents.clear()
            pendingSwitchServerID = nil
            await deps.coordinator.logout()
        }
    }

    @ViewBuilder
    private func loginNavigation(initialError: String?) -> some View {
        let cancelAction: (() -> Void)? = pendingSwitchServerID != nil ? {
            deps.pendingIntents.cancelPendingTarget()
            let fallbackID = previousAuthenticatedServerID
            pendingSwitchServerID = nil
            if let fallbackID, let prev = profiles.first(where: { $0.id == fallbackID }) {
                Task {
                    await deps.coordinator.switchServer(to: prev)
                }
            }
        } : nil

        let view = LoginView(
            profiles: profiles,
            coordinator: deps.coordinator,
            initialError: initialError,
            preselectedServerID: pendingSwitchServerID,
            showsCancel: cancelAction != nil,
            cancelTitle: "取消切换",
            onCancel: cancelAction
        )
        NavigationStack { view }
    }

    @MainActor
    private func applySessionStatus(_ next: SessionStatus) async {
        let prevStamp = activeStamp
        if case .authenticated(let profile, let stamp) = next {
            if prevStamp != stamp {
                router.resetForSessionChange()
                settingsState.loadedConfig = nil
                settingsState.configError = nil
                settingsState.channelEditorDirty = false
                bootstrapStore.bind(
                    stamp: stamp,
                    coordinator: deps.coordinator,
                    snapshotStore: deps.snapshotStore,
                    nowProvider: deps.nowProvider
                )
                dashboardStore.bind(
                    stamp: stamp,
                    coordinator: deps.coordinator,
                    snapshotStore: deps.snapshotStore,
                    nowProvider: deps.nowProvider
                )
                logsStore.bind(stamp: stamp)
            }
            sessionStatus = next
            previousAuthenticatedServerID = profile.id
            profiles = await deps.coordinator.currentProfiles()
            if pendingSwitchServerID == profile.id {
                pendingSwitchServerID = nil
            }
            await deps.scheduleBackgroundRefreshIfEligible()
            triggerAutomaticUnlockIfNeeded()
            consumePendingDeepLinkIfReady(columnMode: router.lastColumnMode)
        } else {
            deps.cancelBackgroundRefresh()
            if case .unauthenticated = next { deps.lockController.onSessionInvalidated() }
            router.resetForSessionChange()
            settingsState.loadedConfig = nil
            settingsState.configError = nil
            settingsState.channelEditorDirty = false
            bootstrapStore.bind(
                stamp: nil,
                coordinator: deps.coordinator,
                snapshotStore: deps.snapshotStore,
                nowProvider: deps.nowProvider
            )
            dashboardStore.bind(
                stamp: nil,
                coordinator: deps.coordinator,
                snapshotStore: deps.snapshotStore,
                nowProvider: deps.nowProvider
            )
            logsStore.bind(stamp: nil)
            sessionStatus = next
            profiles = await deps.coordinator.currentProfiles()
        }
    }

    private func logoutWhileLocked() {
        Task {
            await lockController.performLockedLogout {
                deps.pendingIntents.clear()
                pendingSwitchServerID = nil
                await deps.coordinator.logout()
                router.resetForSessionChange()
            }
        }
    }

    private func triggerAutomaticUnlockIfNeeded(sceneIsActive: Bool? = nil) {
        let active = sceneIsActive ?? (lockController.isSceneActive(sceneID) || UIApplication.shared.applicationState == .active)
        guard active, isAuthenticated, deps.biometricLockEnabled, lockController.isLocked else {
            return
        }
        Task {
            let ok = await deps.lockController.requestAutomaticUnlockIfNeeded(
                isSceneActive: active,
                isAuthenticated: isAuthenticated,
                lockEnabled: deps.biometricLockEnabled,
                expectedStamp: activeStamp,
                currentStamp: { self.activeStamp },
                adapter: deps.biometricAdapter
            )
            if ok {
                consumePendingDeepLinkIfReady(columnMode: router.lastColumnMode)
            }
        }
    }

    private func triggerUnlock() {
        Task {
            let ok = await deps.lockController.unlock(
                expectedStamp: activeStamp,
                currentStamp: { self.activeStamp },
                adapter: deps.biometricAdapter
            )
            if ok {
                consumePendingDeepLinkIfReady(columnMode: router.lastColumnMode)
            }
        }
    }

    private func consumePendingDeepLinkIfReady(columnMode: WorkspaceColumnMode) {
        guard case .authenticated(let profile, _) = sessionStatus else { return }
        if let link = deps.consumePendingDeepLinkIfReady(
            isAuthenticated: true,
            activeServerID: profile.id
        ) {
            router.apply(deepLink: link, activeServerID: profile.id, columnMode: columnMode)
        }
    }
}

private struct PrivacyLockWindowBridge: View {
    @ObservedObject var lockController: AppLockController
    let sceneID: UUID
    let forcedDarkMode: Bool
    let preferredColorScheme: ColorScheme?
    let onUnlock: () -> Void
    let onLogoutConfirmed: () -> Void

    var body: some View {
        PrivacyLockWindowHost(
            isCurtainVisible: lockController.isCurtainVisible(for: sceneID),
            isLockedOrLoggingOut: lockController.isLocked || lockController.isLoggingOut,
            message: lockController.lockMessage,
            isAuthenticating: lockController.isAuthenticating,
            isLoggingOut: lockController.isLoggingOut,
            isRetryRequired: lockController.isRetryRequired,
            forcedDarkMode: forcedDarkMode,
            preferredColorScheme: preferredColorScheme,
            onUnlock: onUnlock,
            onLogoutConfirmed: onLogoutConfirmed
        )
    }
}

private struct AdaptiveSplitHost<Sidebar: View, Content: View, Detail: View>: View {
    @Binding var showsPrimarySidebar: Bool
    let usesMiddleColumn: Bool
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let content: () -> Content
    @ViewBuilder let detail: () -> Detail

    private func desiredVisibility(showSidebar: Bool) -> NavigationSplitViewVisibility {
        if usesMiddleColumn {
            return showSidebar ? .all : .doubleColumn
        } else {
            return showSidebar ? .all : .detailOnly
        }
    }

    var body: some View {
        Group {
            if usesMiddleColumn {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebar()
                        .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 280)
                } content: {
                    content()
                        .navigationSplitViewColumnWidth(min: 300, ideal: 390, max: 480)
                } detail: {
                    detail()
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebar()
                        .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 280)
                } detail: {
                    detail()
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        .onAppear {
            columnVisibility = desiredVisibility(showSidebar: showsPrimarySidebar)
        }
        .onChange(of: showsPrimarySidebar) { _, show in
            columnVisibility = desiredVisibility(showSidebar: show)
        }
        .onChange(of: usesMiddleColumn) { _, _ in
            columnVisibility = desiredVisibility(showSidebar: showsPrimarySidebar)
        }
    }
}
