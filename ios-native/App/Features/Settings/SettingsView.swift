import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

struct SettingsView: View {
    @ObservedObject var deps: AppDependencies
    @ObservedObject var bootstrapStore: BootstrapStore
    @ObservedObject var router: SceneRouter

    let activeProfile: ServerProfile
    let activeStamp: SessionStamp
    let onLogoutConfirmed: () -> Void
    let onSyncDeviceReminders: () async -> ReconcileSummary?

    @State private var loadedConfig: SafeConfig?
    @State private var serverVersion: String?
    @State private var isLoadingConfig = false
    @State private var configError: String?
    @State private var confirmLogout = false

    private var effectiveConfig: SafeConfig? {
        loadedConfig ?? bootstrapStore.data?.config
    }

    private var hasConfig: Bool {
        effectiveConfig != nil
    }

    var body: some View {
        LegacyNavigationHost(path: $router.settingsPath) {
            Form {
                if effectiveConfig?.isDefaultPassword == true {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("正在使用默认密码")
                                    .font(.subheadline.weight(.semibold))
                                Text("建议前往「账号与应用锁」尽快修改管理员密码以保障实例安全。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .accessibilityIdentifier("settings_default_password_banner")
                }

                if let configError, !hasConfig {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("配置尚未加载", systemImage: "wifi.exclamationmark")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.orange)
                            Text(configError)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text("可先切换实例、退出登录或点击重试；依赖服务端配置的设置项已暂时禁用。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("重试加载配置") {
                                Task { await loadConfig(force: true) }
                            }
                            .accessibilityIdentifier("settings_retry_config_button")
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("账号与实例") {
                    LabeledRow(title: "实例", value: activeProfile.name)
                    LabeledRow(title: "地址", value: activeProfile.baseUrl)
                    LabeledRow(title: "账号", value: activeProfile.username)
                    if let ver = serverVersion ?? bootstrapStore.data?.version, !ver.isEmpty {
                        LabeledRow(title: "服务端版本", value: ver)
                    }

                    Button {
                        router.isShowingServerPicker = true
                    } label: {
                        Label("切换或管理实例", systemImage: "server.rack")
                    }
                    .accessibilityIdentifier("settings_server_picker_button")

                    if let cfg = effectiveConfig {
                        NavigationLink {
                            AccountView(
                                deps: deps,
                                initialConfig: cfg,
                                stamp: activeStamp,
                                onConfigUpdated: { next in loadedConfig = next },
                                onRequireRelogin: onLogoutConfirmed
                            )
                        } label: {
                            Label("账号与应用锁", systemImage: "person.badge.key")
                        }
                        .accessibilityIdentifier("settings_account_link")
                    } else {
                        disabledRow(title: "账号与应用锁", systemImage: "person.badge.key")
                    }
                }

                Section("通知与小组件") {
                    if let cfg = effectiveConfig {
                        NavigationLink {
                            ScheduleView(
                                coordinator: deps.coordinator,
                                bootstrapStore: bootstrapStore,
                                initialConfig: cfg,
                                stamp: activeStamp,
                                nowProvider: deps.nowProvider,
                                onConfigUpdated: { next in loadedConfig = next },
                                onSyncDeviceReminders: onSyncDeviceReminders
                            )
                        } label: {
                            Label("时区与通知时段", systemImage: "clock.badge.checkmark")
                        }
                        .accessibilityIdentifier("settings_schedule_link")

                        NavigationLink {
                            ChannelsView(
                                coordinator: deps.coordinator,
                                initialConfig: cfg,
                                stamp: activeStamp,
                                onConfigUpdated: { next in loadedConfig = next }
                            )
                        } label: {
                            HStack {
                                Label("通知渠道", systemImage: "paperplane")
                                Spacer()
                                Text("\(cfg.enabledNotifiers.count) 已启用")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("settings_channels_link")
                    } else {
                        disabledRow(title: "时区与通知时段", systemImage: "clock.badge.checkmark")
                        disabledRow(title: "通知渠道", systemImage: "paperplane")
                    }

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

                Section("外观与导航") {
                    NavigationLink {
                        NavigationViewEditor(deps: deps)
                    } label: {
                        HStack {
                            Label("外观与导航", systemImage: "paintbrush")
                            Spacer()
                            Text("\(deps.navPrefs.themeMode.title) · \(deps.navPrefs.palette.title)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("settings_navigation_link")
                }

                Section("数据与集成") {
                    if let cfg = effectiveConfig {
                        NavigationLink {
                            IntegrationView(
                                coordinator: deps.coordinator,
                                initialConfig: cfg,
                                activeProfile: activeProfile,
                                stamp: activeStamp,
                                onConfigUpdated: { next in loadedConfig = next }
                            )
                        } label: {
                            Label("MCP 与第三方 API", systemImage: "cpu")
                        }
                        .accessibilityIdentifier("settings_integration_link")
                    } else {
                        disabledRow(title: "MCP 与第三方 API", systemImage: "cpu")
                    }

                    NavigationLink {
                        BackupView(
                            coordinator: deps.coordinator,
                            bootstrapStore: bootstrapStore,
                            snapshotStore: deps.snapshotStore,
                            activeProfile: activeProfile,
                            stamp: activeStamp,
                            nowProvider: deps.nowProvider
                        )
                    } label: {
                        Label("备份与恢复", systemImage: "externaldrive.badge.timemachine")
                    }
                    .accessibilityIdentifier("settings_backup_link")
                }

                Section("版本") {
                    NavigationLink {
                        AboutView(
                            deps: deps,
                            serverVersion: serverVersion ?? bootstrapStore.data?.version
                        )
                    } label: {
                        HStack {
                            Label("版本与更新", systemImage: "info.circle")
                            Spacer()
                            Text("v\(AppIdentity.current.marketingVersion)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("settings_about_link")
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
            .refreshable {
                await loadConfig(force: true)
            }
            .task(id: activeStamp) {
                await loadConfig(force: false)
            }
            .alert("退出当前实例？", isPresented: $confirmLogout) {
                Button("取消", role: .cancel) {}
                Button("退出登录", role: .destructive) {
                    onLogoutConfirmed()
                }
            } message: {
                Text("将清除本机登录凭证、离线缓存与小组件快照，不影响服务端数据。")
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

    private func disabledRow(title: String, systemImage: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
                .foregroundStyle(.secondary)
            Spacer()
            Text("需加载配置")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func loadConfig(force: Bool) async {
        if isLoadingConfig && !force { return }
        guard await deps.coordinator.isCurrent(stamp: activeStamp),
              let client = await deps.coordinator.currentClient() else { return }
        isLoadingConfig = true
        configError = nil
        defer { isLoadingConfig = false }
        let repo = ConfigRepository(client: client)
        do {
            let cfg = try await repo.getConfig()
            guard await deps.coordinator.isCurrent(stamp: activeStamp) else { return }
            loadedConfig = cfg
            if let ver = try? await repo.getServerVersion(), !ver.isEmpty {
                serverVersion = ver
            }
        } catch {
            guard await deps.coordinator.isCurrent(stamp: activeStamp) else { return }
            configError = error.localizedDescription
        }
    }
}

struct LabeledRow: View {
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
