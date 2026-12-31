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

// Toolbar groups already own their glass surface. Only standalone actions
// and the most important confirmation opt in to a button material.
private struct NativeActionStyle: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let prominent: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

extension View {
    func nativeAction(prominent: Bool = false) -> some View {
        modifier(NativeActionStyle(prominent: prominent))
    }
}

struct ActionGlyph: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.body.weight(.medium))
            .imageScale(.medium)
            .frame(minWidth: 22, minHeight: 22, alignment: .center)
    }
}

struct SettingsGlyph: View {
    let symbol: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 29
    var body: some View {
        let size = min(side, 38)
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size * 0.52, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}
