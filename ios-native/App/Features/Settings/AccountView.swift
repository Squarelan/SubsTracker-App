import SwiftUI
import SubsTrackerCore

struct AccountView: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @ObservedObject var deps: AppDependencies
    let initialConfig: SafeConfig
    let stamp: SessionStamp
    let onConfigUpdated: (SafeConfig) -> Void
    let onRequireRelogin: () -> Void

    @State private var username: String
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSaving = false
    @State private var feedback: String?
    @State private var errorMessage: String?
    @State private var lockMessage: String?
    @State private var requiresReloginAlert = false

    init(
        deps: AppDependencies,
        initialConfig: SafeConfig,
        stamp: SessionStamp,
        onConfigUpdated: @escaping (SafeConfig) -> Void,
        onRequireRelogin: @escaping () -> Void
    ) {
        self.deps = deps
        self.initialConfig = initialConfig
        self.stamp = stamp
        self.onConfigUpdated = onConfigUpdated
        self.onRequireRelogin = onRequireRelogin
        _username = State(initialValue: initialConfig.adminUsername)
    }

    private var canSave: Bool {
        !isSaving && ScheduleNormalization.isValidAdminUsername(username)
    }

    var body: some View {
        Form {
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
                TextField("管理员用户名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("account_username_field")

                SecureField("新密码（留空表示不修改）", text: $newPassword)
                    .textContentType(.newPassword)
                    .accessibilityIdentifier("account_new_password_field")

                if !newPassword.isEmpty || !confirmPassword.isEmpty {
                    SecureField("确认新密码", text: $confirmPassword)
                        .textContentType(.newPassword)
                        .accessibilityIdentifier("account_confirm_password_field")
                }

                Button {
                    Task { await saveCredentials() }
                } label: {
                    HStack {
                        Spacer()
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("保存账号设置")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(!canSave)
                .accessibilityIdentifier("account_save_button")
            } header: {
                Text("管理员账号")
            } footer: {
                Text("修改用户名或密码后，服务端将轮换登录令牌；若令牌轮换失败，系统会要求重新登录。")
            }

            Section {
                Toggle("应用锁（Face ID / 密码）", isOn: Binding(
                    get: { deps.biometricLockEnabled },
                    set: { target in
                        Task { await toggleAppLock(to: target) }
                    }
                ))
                .accessibilityIdentifier("account_applock_toggle")

                if let lockMessage {
                    Text(lockMessage)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                if !deps.biometricAdapter.isAvailable() {
                    Button("安全退出当前实例", role: .destructive) {
                        onRequireRelogin()
                    }
                }
            } header: {
                Text("应用锁与隐私")
            } footer: {
                Text("开启和关闭应用锁均需通过系统设备认证，取消验证不会变更当前状态。")
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("账号与应用锁")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            newPassword = ""
            confirmPassword = ""
        }
        .alert("需要重新登录", isPresented: $requiresReloginAlert) {
            Button("重新登录", role: .destructive) {
                onRequireRelogin()
            }
        } message: {
            Text("账号凭据已变更，但当前会话无法自动续期，请使用新凭据重新登录。")
        }
    }

    private func toggleAppLock(to newValue: Bool) async {
        lockMessage = nil
        let reason = newValue ? "验证身份以开启 SubsTracker 应用锁" : "验证身份以关闭 SubsTracker 应用锁"
        guard deps.biometricAdapter.isAvailable() else {
            lockMessage = "当前设备无法使用生物或系统认证。如需解除访问，请选择安全退出当前实例。"
            return
        }
        let result = await deps.biometricAdapter.authenticate(reason: reason)
        switch result {
        case .success:
            deps.biometricLockEnabled = newValue
            lockMessage = newValue ? "已开启应用锁" : "已关闭应用锁"
        case .cancelled(let msg):
            lockMessage = msg
        case .unavailable(let msg):
            lockMessage = msg
        case .failed(let msg):
            lockMessage = msg
        }
    }

    private func saveCredentials() async {
        errorMessage = nil
        feedback = nil
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ScheduleNormalization.isValidAdminUsername(trimmedUser) else {
            errorMessage = "用户名长度需在 2 至 64 个字符之间"
            return
        }
        if let pwdError = ScheduleNormalization.validatePasswordChange(newPassword: newPassword, confirmPassword: confirmPassword) {
            errorMessage = pwdError
            return
        }
        guard await deps.coordinator.isCurrent(stamp: stamp),
              let client = await deps.coordinator.currentClient() else {
            errorMessage = "会话已切换，请返回重试"
            return
        }

        let changedPassword = !newPassword.isEmpty
        var patch: [String: Any] = ["ADMIN_USERNAME": trimmedUser]
        if changedPassword {
            patch["ADMIN_PASSWORD"] = newPassword
        }

        isSaving = true
        defer { isSaving = false }

        do {
            let result = try await ConfigRepository(client: client).updateConfig(patch)
            guard await deps.coordinator.isCurrent(stamp: stamp) else { return }
            newPassword = ""
            confirmPassword = ""
            onConfigUpdated(result.config)
            if changedPassword {
                deps.legacyRevoker?.revokeLegacyCredentials(serverID: stamp.serverID)
            }
            if changedPassword && result.rotatedSession == nil {
                requiresReloginAlert = true
                return
            }
            feedback = result.rotatedSession != nil
                ? "账号设置已保存，并已安全刷新会话"
                : "账号设置已保存"
        } catch let apiErr as APIError {
            guard await deps.coordinator.isCurrent(stamp: stamp) else { return }
            if apiErr.statusCode == 401 {
                requiresReloginAlert = true
            } else {
                errorMessage = apiErr.message
            }
        } catch {
            guard await deps.coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = error.localizedDescription
        }
    }
}
