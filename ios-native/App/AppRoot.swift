import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

struct AppRoot: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var deps: AppDependencies

    @StateObject private var router = SceneRouter()
    @StateObject private var bootstrapStore = BootstrapStore()
    @StateObject private var pendingIntents = PendingIntentQueue()
    @StateObject private var lockController = AppLockController()

    @State private var sessionStatus: SessionStatus = .loading(errorMessage: nil)
    @State private var profiles: [ServerProfile] = []
    @State private var pendingSwitchServerID: String?
    @State private var previousAuthenticatedServerID: String?
    @State private var confirmLogout = false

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
                if deps.biometricLockEnabled && !deps.startUnlockedForLockTest {
                    lockController.onColdLaunch(lockEnabled: true)
                }
                let stream = await deps.coordinator.updates()
                let listener = Task {
                    for await next in stream {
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
                            }
                            sessionStatus = next
                            previousAuthenticatedServerID = profile.id
                            profiles = await deps.coordinator.currentProfiles()
                            if pendingSwitchServerID == profile.id {
                                pendingSwitchServerID = nil
                            }
                            consumePendingDeepLinkIfReady()
                        } else {
                            lockController.onSessionInvalidated()
                            router.resetForSessionChange()
                            bootstrapStore.bind(
                                stamp: nil,
                                coordinator: deps.coordinator,
                                snapshotStore: deps.snapshotStore,
                                nowProvider: deps.nowProvider
                            )
                            sessionStatus = next
                            profiles = await deps.coordinator.currentProfiles()
                        }
                    }
                }
                await deps.coordinator.restoreSession()
                let settled = await deps.coordinator.currentStatus()
                if sessionStatus != settled {
                    if case .authenticated(let profile, let stamp) = settled {
                        if activeStamp != stamp {
                            router.resetForSessionChange()
                            bootstrapStore.bind(
                                stamp: stamp,
                                coordinator: deps.coordinator,
                                snapshotStore: deps.snapshotStore,
                                nowProvider: deps.nowProvider
                            )
                        }
                        sessionStatus = settled
                        previousAuthenticatedServerID = profile.id
                    } else {
                        sessionStatus = settled
                    }
                    profiles = await deps.coordinator.currentProfiles()
                    consumePendingDeepLinkIfReady()
                }
                _ = listener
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
                    consumePendingDeepLinkIfReady()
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
            .preferredColorScheme(deps.forcedDarkMode ? .dark : nil)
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
                SubscriptionWorkspace(
                    bootstrapStore: bootstrapStore,
                    router: router,
                    activeProfile: profile,
                    stamp: stamp,
                    coordinator: deps.coordinator,
                    snapshotStore: deps.snapshotStore,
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
                .tabItem {
                    Label(TabID.subscriptions.title, systemImage: TabID.subscriptions.systemImage)
                }
                .tag(TabID.subscriptions)

                upcomingTab(
                    title: TabID.dashboard.title,
                    systemImage: TabID.dashboard.systemImage,
                    note: "订阅统计仪表盘将在后续版本中开放。"
                )
                .tabItem {
                    Label(TabID.dashboard.title, systemImage: TabID.dashboard.systemImage)
                }
                .tag(TabID.dashboard)

                upcomingTab(
                    title: TabID.logs.title,
                    systemImage: TabID.logs.systemImage,
                    note: "通知与运行日志将在后续版本中开放。"
                )
                .tabItem {
                    Label(TabID.logs.title, systemImage: TabID.logs.systemImage)
                }
                .tag(TabID.logs)

                settingsTab(profile: profile)
                    .tabItem {
                        Label(TabID.settings.title, systemImage: TabID.settings.systemImage)
                    }
                    .tag(TabID.settings)
            }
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

    private func settingsTab(profile: ServerProfile) -> some View {
        LegacyNavigationHost(path: $router.settingsPath) {
            Form {
                Section("当前实例") {
                    LabeledContentCompat(title: "名称", value: profile.name)
                    LabeledContentCompat(title: "地址", value: profile.baseUrl)
                    LabeledContentCompat(title: "账号", value: profile.username)
                    if let ver = bootstrapStore.data?.version, !ver.isEmpty {
                        LabeledContentCompat(title: "服务端版本", value: ver)
                    }
                    Button {
                        router.isShowingServerPicker = true
                    } label: {
                        Label("切换或管理实例", systemImage: "server.rack")
                    }
                    .accessibilityIdentifier("settings_server_picker_button")
                }

                Section("通知与小组件") {
                    NavigationLink {
                        LocalReminderView(
                            deps: deps,
                            bootstrapStore: bootstrapStore,
                            activeProfile: activeProfile,
                            stamp: activeStamp
                        )
                    } label: {
                        Label("本地通知与小组件", systemImage: "bell.badge")
                    }
                    .accessibilityIdentifier("settings_local_notify_link")
                }

                Section("安全与隐私") {
                    Toggle("应用锁（Face ID / 密码）", isOn: Binding(
                        get: { deps.biometricLockEnabled },
                        set: { newValue in
                            Task {
                                let res = await deps.biometricAdapter.authenticate(
                                    reason: newValue ? "验证身份以开启 SubsTracker 应用锁" : "验证身份以关闭应用锁"
                                )
                                if res == .success {
                                    deps.biometricLockEnabled = newValue
                                }
                            }
                        }
                    ))
                }

                Section("客户端信息") {
                    LabeledContentCompat(
                        title: "版本",
                        value: "\(AppIdentity.current.marketingVersion) (\(AppIdentity.current.buildNumber))"
                    )
                    LabeledContentCompat(
                        title: "构建标识",
                        value: AppIdentity.current.bundleIdentifier
                    )
                }

                Section {
                    Button("退出当前实例", role: .destructive) {
                        confirmLogout = true
                    }
                    .accessibilityIdentifier("settings_logout_button")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .confirmationDialog("退出当前实例？", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) {
                    Task {
                        pendingIntents.clear()
                        pendingSwitchServerID = nil
                        await deps.coordinator.logout()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将清除本机登录凭证、离线缓存与 Widget 快照，不影响服务端数据。")
            }
        } destination: { route in
            switch route {
            case .localNotifySettings:
                LocalReminderView(
                    deps: deps,
                    bootstrapStore: bootstrapStore,
                    activeProfile: activeProfile,
                    stamp: activeStamp
                )
            case .subscriptionDetail:
                EmptyView()
            }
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
