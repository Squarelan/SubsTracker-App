import Foundation
import SwiftUI
import SubsTrackerCore

@MainActor
public final class SceneRouter: ObservableObject {
    @Published public var selectedTab: TabID = .subscriptions
    @Published public var selectedSubscriptionID: String?
    @Published public var subscriptionPath: [AppRoute] = []
    @Published public var settingsPath: [AppRoute] = []
    @Published public var isShowingServerPicker = false
    @Published public var isShowingFilterSheet = false
    @Published public var crossServerPrompt: ParsedDeepLink?

    public init() {}

    public func resetForSessionChange() {
        selectedSubscriptionID = nil
        subscriptionPath = []
        settingsPath = []
        isShowingFilterSheet = false
        crossServerPrompt = nil
        selectedTab = .subscriptions
    }

    public func apply(deepLink: ParsedDeepLink, activeServerID: String?) {
        if let targetServer = deepLink.serverID, targetServer != activeServerID {
            crossServerPrompt = deepLink
            return
        }
        switch deepLink.target {
        case .subscriptions:
            selectedTab = .subscriptions
            subscriptionPath = []
        case .subscriptionDetail(let id):
            selectedTab = .subscriptions
            selectedSubscriptionID = id
            subscriptionPath = [.subscriptionDetail(id: id)]
        case .dashboard:
            selectedTab = .dashboard
        case .logs:
            selectedTab = .logs
        case .settings:
            selectedTab = .settings
            settingsPath = []
        case .localNotifySettings:
            selectedTab = .settings
            settingsPath = [.localNotifySettings]
        }
    }
}
