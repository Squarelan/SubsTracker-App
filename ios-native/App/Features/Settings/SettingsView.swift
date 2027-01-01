import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

/// Shared config loader & state model for both compact Settings stack and wide iPad double-column Settings.
@MainActor
final class SettingsSessionState: ObservableObject {
    @Published var loadedConfig: SafeConfig?
    @Published var serverVersion: String?
    @Published var isLoadingConfig = false
    @Published var configError: String?
    @Published var channelEditorDirty = false
    @Published var pendingDiscardAction: (() -> Void)?

    func effectiveConfig(bootstrapStore: BootstrapStore) -> SafeConfig? {
        loadedConfig ?? bootstrapStore.data?.config
    }

    func loadConfig(
        force: Bool,
        coordinator: SessionCoordinator,
        stamp: SessionStamp
    ) async {
        if isLoadingConfig && !force { return }
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else { return }
        isLoadingConfig = true
        configError = nil
        defer { isLoadingConfig = false }
        let repo = ConfigRepository(client: client)
        do {
            let cfg = try await repo.getConfig()
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            loadedConfig = cfg
            if let ver = try? await repo.getServerVersion(), !ver.isEmpty {
                serverVersion = ver
            }
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            configError = error.localizedDescription
        }
    }

    func attemptNavigation(_ action: @escaping () -> Void) {
        if channelEditorDirty {
            pendingDiscardAction = action
        } else {
            action()
        }
    }
}

struct SettingsView: View {
    @ObservedObject var deps: AppDependencies
    @ObservedObject var bootstrapStore: BootstrapStore
    @ObservedObject var router: SceneRouter

    let activeProfile: ServerProfile
    let activeStamp: SessionStamp
    let onLogoutConfirmed: () -> Void
    let onSyncDeviceReminders: () async -> ReconcileSummary?

    @StateObject private var state = SettingsSessionState()
    @State private var confirmLogout = false

    private var effectiveConfig: SafeConfig? {
        state.effectiveConfig(bootstrapStore: bootstrapStore)
    }

    private var hasConfig: Bool {
        effectiveConfig != nil
    }

    var body: some View {
        NavigationStack(path: $router.settingsPath) {
            Form {
                if effectiveConfig?.isDefaultPassword == true {
                    defaultPasswordBanner
                }

                if let configError = state.configError, !hasConfig {
                    configErrorSection(configError)
                }

                Section("账号与实例") {
                    LabeledRow(title: "实例", value: activeProfile.name)
                    LabeledRow(title: "地址", value: activeProfile.baseUrl)
                    LabeledRow(title: "账号", value: activeProfile.username)
                    if let ver = state.serverVersion ?? bootstrapStore.data?.version, !ver.isEmpty {
                        LabeledRow(title: "服务端版本", value: ver)
                    }

                    Button {
                        router.isShowingServerPicker = true
                    } label: {
                        Label { Text("切换或管理实例") } icon: { SettingsGlyph(symbol: "arrow.left.arrow.right", color: .indigo) }
                    }
                    .accessibilityIdentifier("settings_server_picker_button")

                    if let cfg = effectiveConfig {
                        NavigationLink {
                            AccountView(
                                deps: deps,
                                initialConfig: cfg,
                                stamp: activeStamp,
                                onConfigUpdated: { next in state.loadedConfig = next },
                                onRequireRelogin: onLogoutConfirmed
                            )
                        } label: {
                            settingsLabel(.account)
                        }
                        .accessibilityIdentifier("settings_account_link")
                    } else {
                        disabledRow(.account)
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
                                onConfigUpdated: { next in state.loadedConfig = next },
                                onSyncDeviceReminders: onSyncDeviceReminders
                            )
                        } label: {
                            settingsLabel(.schedule)
                        }
                        .accessibilityIdentifier("settings_schedule_link")

                        NavigationLink {
                            ChannelsView(
                                coordinator: deps.coordinator,
                                initialConfig: cfg,
                                stamp: activeStamp,
                                onConfigUpdated: { next in state.loadedConfig = next }
                            )
                        } label: {
                            HStack {
                                settingsLabel(.channels)
                                Spacer()
                                Text("\(cfg.enabledNotifiers.count) 已启用")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("settings_channels_link")
                    } else {
                        disabledRow(.schedule)
                        disabledRow(.channels)
                    }

                    NavigationLink {
                        LocalReminderView(
                            deps: deps,
                            bootstrapStore: bootstrapStore,
                            activeProfile: activeProfile,
                            stamp: activeStamp
                        )
                    } label: {
                        settingsLabel(.localNotify)
                    }
                    .accessibilityIdentifier("settings_local_notify_link")
                }

                Section {
                    NavigationLink {
                        NavigationViewEditor(deps: deps)
                    } label: {
                        HStack {
                            settingsLabel(.navigation)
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
                                onConfigUpdated: { next in state.loadedConfig = next }
                            )
                        } label: {
                            settingsLabel(.integration)
                        }
                        .accessibilityIdentifier("settings_integration_link")
                    } else {
                        disabledRow(.integration)
                    }

                    NavigationLink {
                        SubscriptionHistoryView(
                            initialState: "archived",
                            coordinator: deps.coordinator,
                            bootstrapStore: bootstrapStore,
                            snapshotStore: deps.snapshotStore,
                            stamp: activeStamp,
                            nowProvider: deps.nowProvider,
                            onRestored: {
                                deps.notifyDataMutated()
                                _ = await onSyncDeviceReminders()
                            }
                        )
                    } label: {
                        settingsLabel(.history)
                    }
                    .accessibilityIdentifier("settings_history_link")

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
                        settingsLabel(.backup)
                    }
                    .accessibilityIdentifier("settings_backup_link")
                }

                Section {
                    NavigationLink {
                        AboutView(
                            deps: deps,
                            serverVersion: state.serverVersion ?? bootstrapStore.data?.version
                        )
                    } label: {
                        HStack {
                            settingsLabel(.about)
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
            .listSectionSpacing(18)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await state.loadConfig(force: true, coordinator: deps.coordinator, stamp: activeStamp)
            }
            .task(id: activeStamp) {
                await state.loadConfig(force: false, coordinator: deps.coordinator, stamp: activeStamp)
            }
            .alert("退出当前实例？", isPresented: $confirmLogout) {
                Button("取消", role: .cancel) {}
                Button("退出登录", role: .destructive) {
                    onLogoutConfirmed()
                }
            } message: {
                Text("将清除本机登录凭证、离线缓存与小组件快照，不影响服务端数据。")
            }
            .navigationDestination(for: AppRoute.self) { route in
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
    }

    private var defaultPasswordBanner: some View {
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

    private func settingsLabel(_ section: SettingsSectionID) -> some View {
        Label {
            Text(section.title).font(.body.weight(.medium))
        } icon: {
            SettingsGlyph(symbol: section.systemImage, color: section.iconColor)
        }
    }

    private func configErrorSection(_ error: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("配置尚未加载", systemImage: "wifi.exclamationmark")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("可先切换实例、退出登录或点击重试；依赖服务端配置的设置项已暂时禁用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("重试加载配置") {
                    Task { await state.loadConfig(force: true, coordinator: deps.coordinator, stamp: activeStamp) }
                }
                .accessibilityIdentifier("settings_retry_config_button")
            }
            .padding(.vertical, 2)
        }
    }

    private func disabledRow(_ section: SettingsSectionID) -> some View {
        HStack {
            settingsLabel(section).opacity(0.6)
                .foregroundStyle(.secondary)
            Spacer()
            Text("需加载配置")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}

/// Wide iPadOS middle column for Settings. Swaps cleanly between Settings sections and
/// the 11-channel list without ever stacking a 4th column.
struct SettingsSplitContentColumn: View {
    @ObservedObject var deps: AppDependencies
    @ObservedObject var bootstrapStore: BootstrapStore
    @ObservedObject var router: SceneRouter
    @ObservedObject var state: SettingsSessionState

    let activeProfile: ServerProfile
    let activeStamp: SessionStamp
    let onLogoutConfirmed: () -> Void

    @State private var confirmLogout = false
    @State private var savingChannelIDs = Set<String>()
    @State private var channelError: String?
    @State private var channelFeedback: String?

    private var effectiveConfig: SafeConfig? {
        state.effectiveConfig(bootstrapStore: bootstrapStore)
    }

    var body: some View {
        Group {
            if router.isShowingChannelsColumn, let cfg = effectiveConfig {
                channelsList(cfg)
            } else {
                settingsList
            }
        }
        .refreshable {
            await state.loadConfig(force: true, coordinator: deps.coordinator, stamp: activeStamp)
        }
        .task(id: activeStamp) {
            await state.loadConfig(force: false, coordinator: deps.coordinator, stamp: activeStamp)
            if router.selectedSettingsSection == nil {
                router.selectedSettingsSection = effectiveConfig != nil ? .account : .localNotify
            }
        }
        .alert("退出当前实例？", isPresented: $confirmLogout) {
            Button("取消", role: .cancel) {}
            Button("退出登录", role: .destructive) { onLogoutConfirmed() }
        } message: {
            Text("将清除本机登录凭证、离线缓存与小组件快照，不影响服务端数据。")
        }
        .alert(
            "放弃未保存的渠道修改？",
            isPresented: Binding(
                get: { state.pendingDiscardAction != nil },
                set: { if !$0 { state.pendingDiscardAction = nil } }
            )
        ) {
            Button("继续编辑", role: .cancel) { state.pendingDiscardAction = nil }
            Button("放弃修改", role: .destructive) {
                let action = state.pendingDiscardAction
                state.pendingDiscardAction = nil
                state.channelEditorDirty = false
                action?()
            }
        } message: {
            Text("当前渠道编辑包含未保存更改，切换后将会丢失。")
        }
    }

    private var settingsList: some View {
        List {
            if effectiveConfig?.isDefaultPassword == true {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(.orange)
                        Text("正在使用默认密码，建议尽快修改。")
                            .font(.footnote)
                    }
                }
                .accessibilityIdentifier("settings_default_password_banner")
            }

            if let err = state.configError, effectiveConfig == nil {
                Section {
                    Label(err, systemImage: "wifi.exclamationmark")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    Button("重试加载配置") {
                        Task { await state.loadConfig(force: true, coordinator: deps.coordinator, stamp: activeStamp) }
                    }
                    .accessibilityIdentifier("settings_retry_config_button")
                }
            }

            Section("账号与实例") {
                settingsRow(.account, enabled: effectiveConfig != nil)
            }

            Section("通知与小组件") {
                settingsRow(.schedule, enabled: effectiveConfig != nil)
                settingsRow(
                    .channels,
                    enabled: effectiveConfig != nil,
                    badge: effectiveConfig.map { "\($0.enabledNotifiers.count) 已启用" }
                )
                settingsRow(.localNotify, enabled: true)
            }

            Section("外观与导航") {
                settingsRow(
                    .navigation,
                    enabled: true,
                    badge: "\(deps.navPrefs.themeMode.title) · \(deps.navPrefs.palette.title)"
                )
            }

            Section("数据与集成") {
                settingsRow(.integration, enabled: effectiveConfig != nil)
                settingsRow(.history, enabled: true)
                settingsRow(.backup, enabled: true)
            }

            Section("版本") {
                settingsRow(.about, enabled: true, badge: "v\(AppIdentity.current.marketingVersion)")
            }

            Section {
                Button("退出当前实例", role: .destructive) { confirmLogout = true }
                    .accessibilityIdentifier("settings_logout_button")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func settingsRow(_ section: SettingsSectionID, enabled: Bool, badge: String? = nil) -> some View {
        let isSelected = router.selectedSettingsSection == section
        Button {
            guard enabled else { return }
            state.attemptNavigation {
                router.selectedSettingsSection = section
                if section == .channels {
                    router.isShowingChannelsColumn = true
                    if router.selectedChannelID == nil {
                        router.selectedChannelID = ChannelCatalog.all.first?.id
                    }
                } else {
                    router.isShowingChannelsColumn = false
                }
            }
        } label: {
            HStack {
                Label { Text(section.title) } icon: { SettingsGlyph(symbol: section.systemImage, color: enabled ? section.iconColor : .gray) }
                    .foregroundStyle(enabled ? .primary : .secondary)
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if !enabled {
                    Text("需加载")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if section == .channels {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.14) : Color(.secondarySystemGroupedBackground))
        .accessibilityIdentifier("settings_split_row_\(section.rawValue)")
    }

    private func channelsList(_ cfg: SafeConfig) -> some View {
        List {
            if let channelFeedback {
                Section {
                    Label(channelFeedback, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            if let channelError {
                Section {
                    Label(channelError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                ForEach(ChannelCatalog.all) { channel in
                    let isEnabled = cfg.enabledNotifiers.contains(channel.id)
                    let isConfigured = ChannelCatalog.isConfigured(channel: channel, in: cfg)
                    let isSelected = router.selectedChannelID == channel.id
                    let isBusy = savingChannelIDs.contains(channel.id)

                    HStack(spacing: 10) {
                        Button {
                            state.attemptNavigation {
                                router.selectedChannelID = channel.id
                            }
                        } label: {
                            HStack(spacing: 10) {
                                SettingsGlyph(symbol: channel.systemImage, color: isEnabled ? .accentColor : .gray)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(channel.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(isConfigured ? "已配置" : "未配置")
                                        .font(.caption2)
                                        .foregroundStyle(isConfigured ? .green : .secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("channel_row_\(channel.id)")

                        if isBusy {
                            ProgressView().frame(width: 44)
                        } else {
                            Toggle("", isOn: Binding(
                                get: { isEnabled },
                                set: { next in Task { await toggleChannel(channel.id, enabled: next, config: cfg) } }
                            ))
                            .labelsHidden()
                            .accessibilityIdentifier("channel_toggle_\(channel.id)")
                        }
                    }
                    .listRowBackground(isSelected ? Color.accentColor.opacity(0.14) : Color(.secondarySystemGroupedBackground))
                }
            } header: {
                Text("共 \(ChannelCatalog.all.count) 个通知渠道")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("通知渠道")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    state.attemptNavigation {
                        router.isShowingChannelsColumn = false
                    }
                } label: {
                    Label("返回设置", systemImage: "chevron.left")
                }
                .accessibilityIdentifier("channels_back_to_settings_button")
            }
        }
    }

    private func toggleChannel(_ id: String, enabled: Bool, config current: SafeConfig) async {
        guard !savingChannelIDs.contains(id) else { return }
        channelError = nil
        channelFeedback = nil
        savingChannelIDs.insert(id)
        defer { savingChannelIDs.remove(id) }

        let nextNotifiers = ChannelSaveBuilder.updatedEnabledNotifiers(
            current: current.enabledNotifiers,
            targetID: id,
            enabled: enabled
        )
        guard await deps.coordinator.isCurrent(stamp: activeStamp),
              let client = await deps.coordinator.currentClient() else { return }
        do {
            let result = try await ConfigRepository(client: client).updateConfig([
                "ENABLED_NOTIFIERS": nextNotifiers
            ])
            guard await deps.coordinator.isCurrent(stamp: activeStamp) else { return }
            state.loadedConfig = result.config
            let name = ChannelCatalog.descriptor(for: id)?.title ?? id
            channelFeedback = enabled ? "已启用「\(name)」" : "已停用「\(name)」"
        } catch {
            guard await deps.coordinator.isCurrent(stamp: activeStamp) else { return }
            channelError = "切换失败：\(error.localizedDescription)"
        }
    }
}

/// Wide iPadOS right detail column for Settings & ChannelEditor.
struct SettingsSplitDetailColumn: View {
    @ObservedObject var deps: AppDependencies
    @ObservedObject var bootstrapStore: BootstrapStore
    @ObservedObject var router: SceneRouter
    @ObservedObject var state: SettingsSessionState

    let activeProfile: ServerProfile
    let activeStamp: SessionStamp
    let onLogoutConfirmed: () -> Void
    let onSyncDeviceReminders: () async -> ReconcileSummary?

    private var effectiveConfig: SafeConfig? {
        state.effectiveConfig(bootstrapStore: bootstrapStore)
    }

    var body: some View {
        if router.isShowingChannelsColumn, let cfg = effectiveConfig {
            if let chID = router.selectedChannelID ?? ChannelCatalog.all.first?.id,
               let descriptor = ChannelCatalog.descriptor(for: chID) {
                ChannelEditor(
                    descriptor: descriptor,
                    coordinator: deps.coordinator,
                    initialConfig: cfg,
                    stamp: activeStamp,
                    onSaved: { updated in state.loadedConfig = updated },
                    onDirtyChanged: { dirty in state.channelEditorDirty = dirty }
                )
                .id("\(activeStamp.serverID):\(activeStamp.epoch):channel:\(chID)")
            } else {
                EmptyStateView(systemImage: "paperplane", title: "选择通知渠道", description: "在左侧点选任意渠道进行编辑。")
            }
        } else if let section = router.selectedSettingsSection {
            Group {
                switch section {
                case .account:
                    if let cfg = effectiveConfig {
                        AccountView(
                            deps: deps,
                            initialConfig: cfg,
                            stamp: activeStamp,
                            onConfigUpdated: { next in state.loadedConfig = next },
                            onRequireRelogin: onLogoutConfirmed
                        )
                    } else {
                        loadingPlaceholder
                    }
                case .schedule:
                    if let cfg = effectiveConfig {
                        ScheduleView(
                            coordinator: deps.coordinator,
                            bootstrapStore: bootstrapStore,
                            initialConfig: cfg,
                            stamp: activeStamp,
                            nowProvider: deps.nowProvider,
                            onConfigUpdated: { next in state.loadedConfig = next },
                            onSyncDeviceReminders: onSyncDeviceReminders
                        )
                    } else {
                        loadingPlaceholder
                    }
                case .channels:
                    EmptyStateView(systemImage: "paperplane", title: "选择通知渠道", description: "在左侧点选任意渠道进行编辑。")
                case .localNotify:
                    LocalReminderView(
                        deps: deps,
                        bootstrapStore: bootstrapStore,
                        activeProfile: activeProfile,
                        stamp: activeStamp
                    )
                case .navigation:
                    NavigationViewEditor(deps: deps)
                case .integration:
                    if let cfg = effectiveConfig {
                        IntegrationView(
                            coordinator: deps.coordinator,
                            initialConfig: cfg,
                            activeProfile: activeProfile,
                            stamp: activeStamp,
                            onConfigUpdated: { next in state.loadedConfig = next }
                        )
                    } else {
                        loadingPlaceholder
                    }
                case .history:
                    SubscriptionHistoryView(
                        initialState: "archived",
                        coordinator: deps.coordinator,
                        bootstrapStore: bootstrapStore,
                        snapshotStore: deps.snapshotStore,
                        stamp: activeStamp,
                        nowProvider: deps.nowProvider,
                        onRestored: {
                            deps.notifyDataMutated()
                            _ = await onSyncDeviceReminders()
                        }
                    )
                case .backup:
                    BackupView(
                        coordinator: deps.coordinator,
                        bootstrapStore: bootstrapStore,
                        snapshotStore: deps.snapshotStore,
                        activeProfile: activeProfile,
                        stamp: activeStamp,
                        nowProvider: deps.nowProvider
                    )
                case .about:
                    AboutView(
                        deps: deps,
                        serverVersion: state.serverVersion ?? bootstrapStore.data?.version
                    )
                }
            }
            .id("\(activeStamp.serverID):\(activeStamp.epoch):\(section.rawValue)")
        } else {
            EmptyStateView(
                systemImage: "gearshape",
                title: "选择设置项",
                description: "在左侧列表中点选要管理的配置项。"
            )
        }
    }

    private var loadingPlaceholder: some View {
        ProgressView("正在加载服务端配置…")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
