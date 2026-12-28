import Foundation

public enum AppRoute: Hashable, Sendable {
    case subscriptionDetail(id: String)
    case localNotifySettings
}
