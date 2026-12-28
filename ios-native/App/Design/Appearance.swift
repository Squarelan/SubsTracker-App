import SwiftUI

enum Appearance {
    static func statusColor(isActive: Bool, daysLeft: Int?) -> Color {
        guard isActive else { return .secondary }
        guard let daysLeft else { return .secondary }
        if daysLeft < 0 { return .red }
        if daysLeft <= 7 { return .orange }
        return .green
    }

    static func statusLabel(isActive: Bool, daysLeft: Int?) -> String {
        guard isActive else { return "已停用" }
        guard let daysLeft else { return "日期待确认" }
        if daysLeft < 0 { return "已逾期 \(-daysLeft) 天" }
        if daysLeft == 0 { return "今天到期" }
        if daysLeft == 1 { return "明天到期" }
        return "剩余 \(daysLeft) 天"
    }
}

struct BrandAppIconView: View {
    var size: CGFloat = 64

    var body: some View {
        Image(systemName: "square.stack.3d.up.fill")
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [.accentColor, .accentColor.opacity(0.75)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}
