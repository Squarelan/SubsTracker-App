import Foundation
import SwiftUI
import SubsTrackerCore

@MainActor
public final class SceneRouter: ObservableObject {
    @Published public var selectedTab: TabID = .subscriptions
    @Published public var selectedSubscriptionID: String?
    @Published public var subscriptionPath: [AppRoute] = []
    @Published public var listScrollAnchorID: String?
    @Published public var selectedSettingsSection: SettingsSectionID?
    @Published public var isShowingChannelsColumn: Bool = false
    @Published public var selectedChannelID: String?
    @Published public var settingsPath: [AppRoute] = []
    @Published public var selectedLogSegment: Int = 0
    @Published public var selectedNotifyLogKey: String?
    @Published public var selectedSchedulerLogKey: String?
    @Published public var isShowingServerPicker = false
    @Published public var isShowingFilterSheet = false
    @Published public var crossServerPrompt: ParsedDeepLink?
    @Published public var lastColumnMode: WorkspaceColumnMode = .singleStack

    public init() {}

    public func resetForSessionChange() {
        selectedSubscriptionID = nil
        subscriptionPath = []
        listScrollAnchorID = nil
        selectedSettingsSection = nil
        isShowingChannelsColumn = false
        selectedChannelID = nil
        settingsPath = []
        selectedLogSegment = 0
        selectedNotifyLogKey = nil
        selectedSchedulerLogKey = nil
        isShowingFilterSheet = false
        crossServerPrompt = nil
        selectedTab = .subscriptions
    }

    public func selectSubscription(_ id: String?, in mode: WorkspaceColumnMode) {
        selectedSubscriptionID = id
        if let id {
            listScrollAnchorID = id
        }
        if mode == .singleStack {
            subscriptionPath = id.map { [.subscriptionDetail(id: $0)] } ?? []
        } else {
            subscriptionPath = []
        }
    }

    /// Call when compact navigation pops back to the subscription list so expanding
    /// back to wide mode will NEVER resurrect the exited detail item.
    public func didPopCompactSubscriptionDetail() {
        subscriptionPath = []
        selectedSubscriptionID = nil
    }

    /// Synchronizes navigation state across wide <-> narrow window resizes without
    /// submitting forms, clearing drafts, issuing requests, or opening duplicate sheets.
    public func handleLayoutTransition(from oldMode: WorkspaceColumnMode, to newMode: WorkspaceColumnMode) {
        lastColumnMode = newMode
        guard oldMode != newMode else { return }

        if oldMode != .singleStack && newMode == .singleStack {
            // Wide -> Narrow: push exactly 1 detail layer if a subscription was selected.
            if let id = selectedSubscriptionID {
                subscriptionPath = [.subscriptionDetail(id: id)]
            } else {
                subscriptionPath = []
            }
            if selectedTab == .settings && selectedSettingsSection == .localNotify {
                settingsPath = [.localNotifySettings]
            }
        } else if oldMode == .singleStack && newMode != .singleStack {
            // Narrow -> Wide: sync active compact detail back to right pane; never resurrect exited item.
            if case .subscriptionDetail(let id) = subscriptionPath.last {
                selectedSubscriptionID = id
                listScrollAnchorID = id
            } else if subscriptionPath.isEmpty {
                selectedSubscriptionID = nil
            }
            subscriptionPath = []

            if settingsPath.contains(.localNotifySettings) {
                selectedSettingsSection = .localNotify
                isShowingChannelsColumn = false
            }
            settingsPath = []
        }
    }

    public func apply(
        deepLink: ParsedDeepLink,
        activeServerID: String?,
        columnMode: WorkspaceColumnMode? = nil
    ) {
        if let targetServer = deepLink.serverID, targetServer != activeServerID {
            crossServerPrompt = deepLink
            return
        }
        let effectiveMode = columnMode ?? lastColumnMode
        switch deepLink.target {
        case .subscriptions:
            selectedTab = .subscriptions
            subscriptionPath = []
        case .subscriptionDetail(let id):
            selectedTab = .subscriptions
            selectedSubscriptionID = id
            listScrollAnchorID = id
            subscriptionPath = effectiveMode == .singleStack ? [.subscriptionDetail(id: id)] : []
        case .dashboard:
            selectedTab = .dashboard
        case .logs:
            selectedTab = .logs
        case .settings:
            selectedTab = .settings
            isShowingChannelsColumn = false
            settingsPath = []
        case .localNotifySettings:
            selectedTab = .settings
            selectedSettingsSection = .localNotify
            isShowingChannelsColumn = false
            settingsPath = effectiveMode == .singleStack ? [.localNotifySettings] : []
        }
    }
}
