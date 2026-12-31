import SwiftUI

struct LockScreen: View {
    let message: String?
    let isAuthenticating: Bool
    var isLoggingOut: Bool = false
    var isRetryRequired: Bool = false
    let onUnlock: () -> Void
    let onLogoutConfirmed: () -> Void
    @State private var confirmLogout = false

    private var titleText: String {
        if isLoggingOut { return "正在退出会话…" }
        if isAuthenticating || !isRetryRequired { return "正在验证身份…" }
        return "SubsTracker 已锁定"
    }

    private var subtitleText: String {
        if let message, !message.isEmpty { return message }
        if isLoggingOut { return "正在清理本机凭证，请稍候" }
        if isAuthenticating || !isRetryRequired { return "正在唤起系统身份验证" }
        return "请验证 Face ID 或设备密码以查看订阅内容"
    }

    var body: some View {
        VStack(spacing: 18) {
            BrandAppIconView(size: 64)
            Text(titleText)
                .font(.title3.weight(.semibold))
            Text(subtitleText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
                .accessibilityIdentifier("lock_message_text")

            if isAuthenticating || isLoggingOut || !isRetryRequired {
                ProgressView()
                    .frame(minWidth: 120, minHeight: 44)
                    .accessibilityIdentifier("lock_progress_indicator")
            } else {
                Button(action: onUnlock) {
                    Label("重新验证", systemImage: "faceid")
                        .frame(minWidth: 120)
                }
                .nativeAction(prominent: true)
                .controlSize(.large)
                .accessibilityIdentifier("lock_unlock_button")
            }

            if !isLoggingOut {
                Button("退出当前会话", role: .destructive) {
                    confirmLogout = true
                }
                .font(.subheadline)
                .accessibilityIdentifier("lock_logout_button")
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .confirmationDialog("退出当前实例会话？", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive, action: onLogoutConfirmed)
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅清除本机登录凭证，不影响服务端数据。")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lock_screen")
    }
}
