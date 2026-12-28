import Foundation

public enum TabID: String, CaseIterable, Identifiable, Codable, Sendable {
    case subscriptions
    case dashboard
    case logs
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .subscriptions: return "订阅"
        case .dashboard: return "仪表盘"
        case .logs: return "日志"
        case .settings: return "设置"
        }
    }

    public var systemImage: String {
        switch self {
        case .subscriptions: return "square.stack.3d.up"
        case .dashboard: return "chart.bar"
        case .logs: return "list.bullet.rectangle"
        case .settings: return "gearshape"
        }
    }
}
