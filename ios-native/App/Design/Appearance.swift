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
        Image(systemName: "rectangle.stack.fill")
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                Color.accentColor,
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
        #if compiler(>=6.2)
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
        #else
        if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
        #endif
    }
}

extension View {
    func nativeAction(prominent: Bool = false) -> some View {
        modifier(NativeActionStyle(prominent: prominent))
    }
}

/// Let the OS supply its localized toolbar glyph and material for each role.
/// The explicit title is used on older systems and by VoiceOver.
struct SystemToolbarAction: View {
    enum Kind { case confirm, cancel, close }
    let kind: Kind
    let title: String
    var busy: Bool
    let action: () -> Void

    init(_ kind: Kind, _ title: String, busy: Bool = false, action: @escaping () -> Void) {
        self.kind = kind
        self.title = title
        self.busy = busy
        self.action = action
    }

    @ViewBuilder var body: some View {
        if busy {
            ProgressView().accessibilityLabel("正在保存")
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                switch kind {
                case .confirm:
                    Button(role: .confirm, action: action).accessibilityLabel(title)
                case .cancel:
                    Button(role: .cancel, action: action).accessibilityLabel(title)
                case .close:
                    Button(role: .close, action: action).accessibilityLabel(title)
                }
            } else {
                Button(title, action: action)
            }
            #else
            Button(title, action: action)
            #endif
        }
    }
}

// A single flat silhouette in a continuous square. The image and background
// scale together, independently of the symbol's intrinsic aspect ratio.
struct SettingsGlyph: View {
    let symbol: String
    let color: Color
    var large = false
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 28

    var body: some View {
        let size = min(side, 36) * (large ? 1.32 : 1)
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .symbolRenderingMode(.monochrome)
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .frame(width: size * 0.62, height: size * 0.62)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.255, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension SettingsSectionID {
    var iconColor: Color {
        switch self {
        case .account, .channels: return .blue
        case .schedule: return .orange
        case .localNotify: return .red
        case .navigation: return .black
        case .integration: return .indigo
        case .backup: return .teal
        case .about: return .gray
        }
    }
}
