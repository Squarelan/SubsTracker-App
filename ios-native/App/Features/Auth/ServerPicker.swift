import SwiftUI
import SubsTrackerCore

struct ServerPicker: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ServerListModel
    @State private var showingAddServer = false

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
                Button("关闭") { dismiss() }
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

        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }.navigationViewStyle(.stack)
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
        if #available(iOS 16.0, *) {
            NavigationStack { form }
        } else {
            NavigationView { form }.navigationViewStyle(.stack)
        }
    }
}
