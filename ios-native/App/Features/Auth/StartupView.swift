import SwiftUI

struct StartupView: View {
    let errorMessage: String?
    let onRetry: () -> Void
    let onFallbackToLogin: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            BrandAppIconView(size: 72)
            Text(errorMessage == nil ? "正在恢复会话" : "会话恢复遇到问题")
                .font(.title3.weight(.semibold))
            if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                Button("重试", action: onRetry)
                    .nativeAction(prominent: true)
                    .controlSize(.large)
                Button("返回登录", action: onFallbackToLogin)
                    .nativeAction()
            } else {
                ProgressView()
                Text("正在安全读取实例凭证…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startup_view")
    }
}
