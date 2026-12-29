import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

struct AppRoot: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var deps: AppDependencies

    @StateObject private var router = SceneRouter()
    @StateObject private var bootstrapStore = BootstrapStore()
    @StateObject private var dashboardStore = DashboardStore()
    @StateObject private var logsStore = LogsStore()
    @StateObject private var pendingIntents = PendingIntentQueue()
    @StateObject private var lockController = AppLockController()

    @State private var sessionStatus: SessionStatus = .loading(errorMessage: nil)
    @State private var profiles: [ServerProfile] = []
    @State private var pendingSwitchServerID: String?
    @State private var previousAuthenticatedServerID: String?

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

    var body: some View {
        rootContent
            .background(
                PrivacyLockWindowHost(
                    isCurtainVisible: lockController.isPrivacyCurtainVisible && (isAuthenticated || lockController.isLoggingOut),
                    isLockedOrLoggingOut: lockController.isLocked || lockController.isLoggingOut,
                    message: lockController.lockMessage,
                    isAuthenticating: lockController.isAuthenticating,
                    isLoggingOut: lockController.isLoggingOut,
                    forcedDarkMode: deps.forcedDarkMode,
                    onUnlock: triggerUnlock,
                    onLogoutConfirmed: {
                        Task {
                            await lockController.performLockedLogout {
                                pendingIntents.clear()
                                pendingSwitchServerID = nil
                                await deps.coordinator.logout()
                                router.resetForSessionChange()
                            }
                        }
                    }
                )
            )
            .task {
                let stream = await deps.coordinator.updates()
                Task {
                    await deps.performStartupSequence(lockController: lockController)
                }
                for await next in stream {
                    await applySessionStatus(next)
                }
            }
            .onOpenURL { url in
                guard let parsed = DeepLinkParser.parse(url, acceptedSchemes: acceptedSchemes) else { return }
                pendingIntents.enqueue(parsed, now: deps.nowProvider())
                consumePendingDeepLinkIfReady()
            }
            .onReceive(NotificationCenter.default.publisher(for: .subsTrackerOpenDeepLink)) { note in
                guard let url = note.object as? URL,
                      let parsed = DeepLinkParser.parse(url, acceptedSchemes: acceptedSchemes) else { return }
                pendingIntents.enqueue(parsed, now: deps.nowProvider())
                consumePendingDeepLinkIfReady()
            }
            .onChange(of: bootstrapStore.dataVersion) { _ in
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
                }
            }
            .onChange(of: scenePhase) { phase in
                let mapped: AppScenePhase
                switch phase {
                case .active: mapped = .active
                case .inactive: mapped = .inactive
                case .background: mapped = .background
                @unknown default: mapped = .inactive
                }
                lockController.handleScenePhase(
                    mapped,
                    isAuthenticated: isAuthenticated,
                    lockEnabled: deps.biometricLockEnabled,
                    now: Date()
                )
                if mapped == .active {
                    if deps.pendingMigrationRetry {
                        Task {
                            await deps.retryDeferredMigrationIfNeeded(lockController: lockController)
                        }
                    }
                    consumePendingDeepLinkIfReady()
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
                        pendingIntents.cancelPendingTarget()
                    }
                    Button("切换并打开") {
                        // Retain target BEFORE switching; dispatch happens ONLY after authenticated(stamp) arrives.
                        pendingIntents.retainAfterSwitchConfirmation(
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
                        pendingIntents.cancelPendingTarget()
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
            .sheet(isPresented: $router.isShowingServerPicker) {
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
            .preferredColorScheme(deps.forcedDarkMode ? .dark : deps.navPrefs.themeMode.colorScheme)
            .tint(deps.navPrefs.palette.color)
            .onChange(of: deps.navPrefs.tabs) { _ in
                if !deps.navPrefs.isVisible(tabID: router.selectedTab.rawValue) {
                    router.selectedTab = .subscriptions
                }
            }
    }

    private var crossServerAlertTitle: String {
        if let serverID = router.crossServerPrompt?.serverID,
           profiles.contains(where: { $0.id == serverID }) {
            return "切换实例并打开链接？"
        }
        return "无法打开链接"
    }

    @ViewBuilder
    private var rootContent: some View {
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
            TabView(selection: $router.selectedTab) {
                ForEach(deps.navPrefs.visibleTabs) { tabItem in
                    if let tab = TabID(rawValue: tabItem.id) {
                        tabContent(for: tab, profile: profile, stamp: stamp)
                            .tabItem {
                                Label(tabItem.title, systemImage: tab.systemImage)
                            }
                            .tag(tab)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tabContent(for tab: TabID, profile: ServerProfile, stamp: SessionStamp) -> some View {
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
                onLogoutConfirmed: {
                    Task {
                        pendingIntents.clear()
                        pendingSwitchServerID = nil
                        await deps.coordinator.logout()
                    }
                },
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

    @ViewBuilder
    private func loginNavigation(initialError: String?) -> some View {
        let cancelAction: (() -> Void)? = pendingSwitchServerID != nil ? {
            pendingIntents.cancelPendingTarget()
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
        if #available(iOS 16.0, *) {
            NavigationStack { view }
        } else {
            NavigationView { view }.navigationViewStyle(.stack)
        }
    }

    @ViewBuilder
    private func upcomingTab(title: String, systemImage: String, note: String) -> some View {
        let content = EmptyStateView(systemImage: systemImage, title: title, description: note)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }.navigationViewStyle(.stack)
        }
    }

    @MainActor
    private func applySessionStatus(_ next: SessionStatus) async {
        let prevStamp = activeStamp
        if case .authenticated(let profile, let stamp) = next {
            if prevStamp != stamp {
                router.resetForSessionChange()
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
            consumePendingDeepLinkIfReady()
        } else {
            deps.cancelBackgroundRefresh()
            lockController.onSessionInvalidated()
            router.resetForSessionChange()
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

    private func triggerUnlock() {
        Task {
            let ok = await lockController.unlock(
                expectedStamp: activeStamp,
                currentStamp: { self.activeStamp },
                adapter: deps.biometricAdapter
            )
            if ok {
                consumePendingDeepLinkIfReady()
            }
        }
    }

    private func consumePendingDeepLinkIfReady() {
        guard case .authenticated(let profile, _) = sessionStatus else { return }
        if let link = pendingIntents.consumeIfReady(
            isAuthenticated: true,
            isLocked: lockController.isLocked,
            activeServerID: profile.id
        ) {
            router.apply(deepLink: link, activeServerID: profile.id)
        }
    }
}

private struct LabeledContentCompat: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
