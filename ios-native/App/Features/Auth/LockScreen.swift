import SwiftUI

struct LockScreen: View {
    let message: String?
    let isAuthenticating: Bool
    var isLoggingOut: Bool = false
    let onUnlock: () -> Void
    let onLogoutConfirmed: () -> Void
    @State private var confirmLogout = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 52))
                .foregroundStyle(.tint)
            Text(isLoggingOut ? "正在退出会话…" : "SubsTracker 已锁定")
                .font(.title3.weight(.semibold))
            Text(message ?? (isLoggingOut ? "正在清理本机凭证，请稍候" : "请验证 Face ID 或设备密码以查看订阅内容"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
                .accessibilityIdentifier("lock_message_text")
            Button(action: onUnlock) {
                if isAuthenticating || isLoggingOut {
                    ProgressView()
                        .frame(minWidth: 120)
                } else {
                    Label("立即解锁", systemImage: "faceid")
                        .frame(minWidth: 120)
                }
            }
            .nativeAction(prominent: true)
            .controlSize(.large)
            .disabled(isAuthenticating || isLoggingOut)
            .accessibilityIdentifier("lock_unlock_button")

            Button("退出当前会话", role: .destructive) {
                confirmLogout = true
            }
            .font(.subheadline)
            .disabled(isLoggingOut)
            .accessibilityIdentifier("lock_logout_button")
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
