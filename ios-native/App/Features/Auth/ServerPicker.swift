import SwiftUI
import SubsTrackerCore

struct ServerPicker: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ServerListModel
    @State private var showingAddServer = false
    @State private var editing: ServerProfile?

    let activeProfile: ServerProfile?
    let coordinator: SessionCoordinator
    let onSessionChanged: () -> Void

    init(
        initialProfiles: [ServerProfile],
        activeProfile: ServerProfile?,
        coordinator: SessionCoordinator,
        onSessionChanged: @escaping () -> Void
    ) {
        self._model = StateObject(wrappedValue: ServerListModel(initialProfiles: initialProfiles))
        self.activeProfile = activeProfile
        self.coordinator = coordinator
        self.onSessionChanged = onSessionChanged
    }

    var body: some View {
        let content = List {
            Section("已保存实例") {
                if model.isLoading && model.profiles.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在读取实例列表…")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(model.profiles) { profile in
                        let isCurrent = profile.id == activeProfile?.id
                        HStack(spacing: 12) {
                            Button {
                                guard !isCurrent, !model.isBusy else { return }
                                model.isBusy = true
                                Task {
                                    await coordinator.switchServer(to: profile)
                                    model.isBusy = false
                                    onSessionChanged()
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isCurrent ? "checkmark.circle.fill" : "server.rack")
                                        .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(profile.name.isEmpty ? profile.hostDisplay : profile.name)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("\(profile.hostDisplay) · \(profile.username)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("server_row_\(profile.id)")

                            Button {
                                editing = profile
                            } label: {
                                Image(systemName: "square.and.pencil")
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .disabled(model.isBusy)
                            .accessibilityLabel("编辑实例 " + profile.name)
                            .accessibilityIdentifier("server_edit_\(profile.id)")

                            Button(role: .destructive) {
                                model.pendingRemoval = profile
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("移除实例 \(profile.name)")
                        }
                    }
                }
            }

            Section {
                Button {
                    showingAddServer = true
                } label: {
                    Label("新增服务器实例", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("切换实例")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.close, "关闭") { dismiss() }
            }
        }
        .task {
            await model.refresh(from: coordinator)
        }
        .confirmationDialog(
            "移除实例",
            isPresented: Binding(
                get: { model.pendingRemoval != nil },
                set: { if !$0 { model.pendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: model.pendingRemoval
        ) { target in
            Button("移除 \(target.hostDisplay)", role: .destructive) {
                model.isBusy = true
                Task {
                    await coordinator.removeServer(id: target.id)
                    await model.refresh(from: coordinator)
                    model.isBusy = false
                    onSessionChanged()
                    if model.profiles.isEmpty {
                        dismiss()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { target in
            Text("仅移除本机保存的「\(target.name)」（\(target.hostDisplay)）及凭证缓存，不影响服务端数据。")
        }
        .sheet(isPresented: $showingAddServer) {
            addServerSheet
        }

        NavigationStack { content }
            .sheet(item: $editing) { profile in
                InstanceEditor(original: profile, coordinator: coordinator) {
                    Task {
                        await model.refresh(from: coordinator)
                        onSessionChanged()
                    }
                }
            }
    }

    @ViewBuilder
    private var addServerSheet: some View {
        let form = LoginView(
            profiles: [],
            coordinator: coordinator,
            initialError: nil,
            showsCancel: true,
            onCancel: { showingAddServer = false },
            onLoggedIn: {
                showingAddServer = false
                onSessionChanged()
                dismiss()
            }
        )
        NavigationStack { form }
    }
}

private struct InstanceEditor: View {
    @Environment(\.dismiss) private var dismiss
    let original: ServerProfile
    let coordinator: SessionCoordinator
    let saved: () -> Void
    @State private var draft: ServerProfile
    @State private var password = ""
    @State private var busy = false
    @State private var errorText: String?

    init(original: ServerProfile, coordinator: SessionCoordinator, saved: @escaping () -> Void) {
        self.original = original
        self.coordinator = coordinator
        self.saved = saved
        _draft = State(initialValue: original)
    }

    private var changesIdentity: Bool {
        ServerProfile.normalizeBaseUrl(draft.baseUrl) != original.baseUrl ||
            draft.username.trimmingCharacters(in: .whitespacesAndNewlines) != original.username
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("实例") {
                    TextField("实例名称", text: $draft.name)
                        .accessibilityIdentifier("server_alias")
                    TextField("服务器网址", text: $draft.baseUrl)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: draft.baseUrl) { _, _ in password = "" }
                }
                Section {
                    TextField("用户名", text: $draft.username)
                        .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: draft.username) { _, _ in password = "" }
                    SecureField(changesIdentity ? "请重新输入登录密码" : "登录密码（留空保留会话）", text: $password)
                        .textContentType(.password)
                } header: {
                    Text("登录凭据")
                } footer: {
                    Text(changesIdentity ? "新地址或账号验证成功后会替换此实例并清除旧缓存。" : "填写密码可重新登录。修改服务端密码请前往“账号与应用锁”。")
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }
            .disabled(busy)
            .navigationTitle("编辑实例")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SystemToolbarAction(.cancel, "取消") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SystemToolbarAction(.confirm, "保存", busy: busy) { save() }
                        .disabled(busy || (changesIdentity && password.isEmpty))
                        .accessibilityIdentifier("server_edit_save")
                }
            }
        }
    }

    private func save() {
        guard !busy else { return }
        busy = true
        errorText = nil
        Task {
            defer { busy = false }
            do {
                try await coordinator.editProfile(original, name: draft.name, baseURL: draft.baseUrl,
                                                  username: draft.username, password: password)
                password = ""
                saved()
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
