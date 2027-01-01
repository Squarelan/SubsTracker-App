import Foundation

public enum AppRoute: Hashable, Sendable {
    case subscriptionDetail(id: String)
    case localNotifySettings
}

public enum SettingsSectionID: String, CaseIterable, Identifiable, Hashable, Sendable {
    case account
    case schedule
    case channels
    case localNotify
    case navigation
    case integration
    case history
    case backup
    case about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .account: return "账号与应用锁"
        case .schedule: return "时区与通知时段"
        case .channels: return "通知渠道"
        case .localNotify: return "本地通知与小组件"
        case .navigation: return "外观与导航"
        case .integration: return "MCP 与第三方 API"
        case .history: return "已归档与回收站"
        case .backup: return "备份与恢复"
        case .about: return "版本与更新"
        }
    }

    public var systemImage: String {
        switch self {
        case .account: return "lock.fill"
        case .schedule: return "clock.fill"
        case .channels: return "paperplane.fill"
        case .localNotify: return "bell.fill"
        case .navigation: return "circle.lefthalf.filled"
        case .integration: return "chevron.left.forwardslash.chevron.right"
        case .history: return "archivebox.fill"
        case .backup: return "icloud.fill"
        case .about: return "info.circle"
        }
    }
}
