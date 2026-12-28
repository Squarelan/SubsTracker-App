import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

struct AppRoot: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var deps: AppDependencies

    @StateObject private var router = SceneRouter()
    @StateObject private var bootstrapStore = BootstrapStore()
    @StateObject private var pendingIntents = PendingIntentQueue()

    @State private var sessionStatus: SessionStatus = .loading(errorMessage: nil)
    @State private var profiles: [ServerProfile] = []
    @State private var isLocked = false
    @State private var lockMessage: String?
    @State private var isAuthenticating = false
    @State private var backgroundedAt: Date?
    @State private var confirmLogout = false

    private var activeProfile: ServerProfile? {
        if case .authenticated(let profile, _) = sessionStatus { return profile }
        return nil
    }

    private var activeStamp: SessionStamp? {
        if case .authenticated(_, let stamp) = sessionStatus { return stamp }
        return nil
    }

    private var acceptedSchemes: Set<String> {
        let current = AppIdentity.current.urlScheme.lowercased()
        return [current, AppIdentity.productionURLScheme, "substracker-preview"]
    }

    var body: some View {
        ZStack {
            rootContent

            if isLocked, case .authenticated = sessionStatus {
                LockScreen(
                    message: lockMessage,
                    isAuthenticating: isAuthenticating,
                    onUnlock: triggerUnlock,
                    onLogoutConfirmed: {
                        Task {
                            isLocked = false
                            await deps.coordinator.logout()
                            router.resetForSessionChange()
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(100)
            }
        }
        .task {
            if deps.biometricLockEnabled {
                isLocked = true
            }
            Task {
                for await next in await deps.coordinator.updates() {
                    let prevStamp = activeStamp
                    if case .authenticated(_, let stamp) = next {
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
                        profiles = await deps.coordinator.currentProfiles()
                        consumePendingDeepLinkIfReady()
                    } else {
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
        }
        .onOpenURL { url in
            guard let parsed = DeepLinkParser.parse(url, acceptedSchemes: acceptedSchemes) else { return }
            pendingIntents.enqueue(parsed, now: deps.nowProvider())
            consumePendingDeepLinkIfReady()
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .background:
                backgroundedAt = Date()
            case .active:
                if deps.biometricLockEnabled,
                   let bg = backgroundedAt,
                   Date().timeIntervalSince(bg) > 5,
                   case .authenticated = sessionStatus {
                    isLocked = true
                    lockMessage = "后台超过 5 秒，请重新验证身份"
                }
                backgroundedAt = nil
                consumePendingDeepLinkIfReady()
            default:
                break
            }
        }
        .alert(
            "切换实例并打开链接？",
            isPresented: Binding(
                get: { router.crossServerPrompt != nil },
                set: { if !$0 { router.crossServerPrompt = nil } }
            ),
            presenting: router.crossServerPrompt
        ) { target in
            Button("取消", role: .cancel) {
                router.crossServerPrompt = nil
            }
            Button("切换并打开") {
                guard let serverID = target.serverID,
                      let destProfile = profiles.first(where: { $0.id == serverID }) else {
                    router.crossServerPrompt = nil
                    return
                }
                Task {
                    await deps.coordinator.switchServer(to: destProfile)
                    router.apply(deepLink: target, activeServerID: destProfile.id)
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
                    nowProvider: deps.nowProvider
                )
                .tabItem {
                    Label(TabID.subscriptions.title, systemImage: TabID.subscriptions.systemImage)
                }
                .tag(TabID.subscriptions)

                p5PlaceholderTab(
                    title: TabID.dashboard.title,
                    systemImage: TabID.dashboard.systemImage,
                    note: "仪表盘（D01）将在 P5 交付，当前 P2 聚焦订阅只读竖切片验证。"
                )
                .tabItem {
                    Label(TabID.dashboard.title, systemImage: TabID.dashboard.systemImage)
                }
                .tag(TabID.dashboard)

                p5PlaceholderTab(
                    title: TabID.logs.title,
                    systemImage: TabID.logs.systemImage,
                    note: "日志中心（L01）将在 P5 交付，当前 P2 聚焦订阅只读竖切片验证。"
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
        let view = LoginView(
            profiles: profiles,
            coordinator: deps.coordinator,
            initialError: initialError
        )
        if #available(iOS 16.0, *) {
            NavigationStack { view }
        } else {
            NavigationView { view }.navigationViewStyle(.stack)
        }
    }

    @ViewBuilder
    private func p5PlaceholderTab(title: String, systemImage: String, note: String) -> some View {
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
                                } else if case .unavailable(let msg) = res {
                                    lockMessage = msg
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
                        await deps.coordinator.logout()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将清除本机登录凭证与 Widget 快照，不影响服务端数据。")
            }
        } destination: { route in
            switch route {
            case .localNotifySettings:
                EmptyStateView(
                    systemImage: "bell.badge",
                    title: "本地通知与小组件",
                    description: "将在 P4 交付完整权限、时段预览与 Widget 对账。"
                )
                .navigationTitle("本地通知与小组件")
                .navigationBarTitleDisplayMode(.inline)
            case .subscriptionDetail:
                EmptyView()
            }
        }
    }

    private func triggerUnlock() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        Task {
            let res = await deps.biometricAdapter.authenticate(reason: "验证身份以解锁 SubsTracker")
            isAuthenticating = false
            switch res {
            case .success:
                isLocked = false
                lockMessage = nil
                consumePendingDeepLinkIfReady()
            case .cancelled(let msg), .unavailable(let msg), .failed(let msg):
                isLocked = true
                lockMessage = msg
            }
        }
    }

    private func consumePendingDeepLinkIfReady() {
        guard case .authenticated(let profile, _) = sessionStatus else { return }
        if let link = pendingIntents.consumeIfReady(isAuthenticated: true, isLocked: isLocked) {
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
