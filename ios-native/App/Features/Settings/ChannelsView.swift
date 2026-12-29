import SwiftUI
import SubsTrackerCore

struct ChannelsView: View {
    let coordinator: SessionCoordinator
    let initialConfig: SafeConfig
    let stamp: SessionStamp
    let onConfigUpdated: (SafeConfig) -> Void

    @State private var config: SafeConfig
    @State private var savingChannelIDs = Set<String>()
    @State private var errorMessage: String?
    @State private var feedback: String?

    init(
        coordinator: SessionCoordinator,
        initialConfig: SafeConfig,
        stamp: SessionStamp,
        onConfigUpdated: @escaping (SafeConfig) -> Void
    ) {
        self.coordinator = coordinator
        self.initialConfig = initialConfig
        self.stamp = stamp
        self.onConfigUpdated = onConfigUpdated
        _config = State(initialValue: initialConfig)
    }

    var body: some View {
        List {
            if let feedback {
                Section {
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                ForEach(ChannelCatalog.all) { channel in
                    let isEnabled = config.enabledNotifiers.contains(channel.id)
                    let isConfigured = ChannelCatalog.isConfigured(channel: channel, in: config)
                    let isBusy = savingChannelIDs.contains(channel.id)

                    HStack(spacing: 12) {
                        NavigationLink {
                            ChannelEditor(
                                descriptor: channel,
                                coordinator: coordinator,
                                initialConfig: config,
                                stamp: stamp,
                                onSaved: { updated in
                                    config = updated
                                    onConfigUpdated(updated)
                                }
                            )
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: channel.systemImage)
                                    .font(.body)
                                    .foregroundStyle(isEnabled ? Color.accentColor : .secondary)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(channel.title)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(isConfigured ? "已配置 · \(channel.subtitle)" : "未配置 · \(channel.subtitle)")
                                        .font(.caption)
                                        .foregroundStyle(isConfigured ? .green : .secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("channel_row_\(channel.id)")

                        if isBusy {
                            ProgressView()
                                .frame(width: 51)
                        } else {
                            Toggle("", isOn: Binding(
                                get: { isEnabled },
                                set: { next in
                                    Task { await toggleChannel(channel.id, enabled: next) }
                                }
                            ))
                            .labelsHidden()
                            .disabled(isBusy)
                            .accessibilityLabel("启用\(channel.title)")
                            .accessibilityIdentifier("channel_toggle_\(channel.id)")
                        }
                    }
                }
            } header: {
                Text("共 \(ChannelCatalog.all.count) 个通知渠道")
            } footer: {
                Text("开关仅变更当前渠道，保留其他已启用的通知渠道；保存失败会自动回滚。")
            }
        }
        .navigationTitle("通知渠道")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await reloadConfig()
        }
        .task {
            await reloadConfig()
        }
    }

    private func reloadConfig() async {
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else { return }
        do {
            let fresh = try await ConfigRepository(client: client).getConfig()
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            config = fresh
            onConfigUpdated(fresh)
        } catch {
            // Preserve last valid config; never overwrite with empty list on fetch error.
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = "刷新渠道状态失败：\(error.localizedDescription)"
        }
    }

    private func toggleChannel(_ id: String, enabled: Bool) async {
        guard !savingChannelIDs.contains(id) else { return }
        errorMessage = nil
        feedback = nil
        savingChannelIDs.insert(id)
        defer { savingChannelIDs.remove(id) }

        let prevConfig = config
        let nextNotifiers = ChannelSaveBuilder.updatedEnabledNotifiers(
            current: prevConfig.enabledNotifiers,
            targetID: id,
            enabled: enabled
        )
        var optimisticDict = prevConfig.dictionary
        optimisticDict["ENABLED_NOTIFIERS"] = nextNotifiers
        config = SafeConfig(dictionary: optimisticDict)

        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            config = prevConfig
            return
        }

        do {
            let result = try await ConfigRepository(client: client).updateConfig([
                "ENABLED_NOTIFIERS": nextNotifiers
            ])
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            config = result.config
            onConfigUpdated(result.config)
            let name = ChannelCatalog.descriptor(for: id)?.title ?? id
            feedback = enabled ? "已启用「\(name)」" : "已停用「\(name)」"
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            config = prevConfig
            errorMessage = "切换失败，已恢复原状态：\(error.localizedDescription)"
        }
    }
}
