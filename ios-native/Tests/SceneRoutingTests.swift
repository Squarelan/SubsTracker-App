import XCTest
import Foundation
@testable import SubsTrackerCore
@testable import SubsTrackerNative
import SubsTrackerShared

final class SceneRoutingTests: XCTestCase {
    @MainActor
    func testWideToNarrowToBackToWideDoesNotResurrectExitedSubscription() {
        let router = SceneRouter()
        router.lastColumnMode = .threeColumn

        // Wide select B
        router.selectSubscription("B", in: .threeColumn)
        XCTAssertEqual(router.selectedSubscriptionID, "B")
        XCTAssertEqual(router.listScrollAnchorID, "B")
        XCTAssertTrue(router.subscriptionPath.isEmpty)

        // Shrink to narrow -> exactly 1 layer of detail B
        router.handleLayoutTransition(from: .threeColumn, to: .singleStack)
        XCTAssertEqual(router.subscriptionPath, [.subscriptionDetail(id: "B")])
        XCTAssertEqual(router.selectedSubscriptionID, "B")

        // User pops back on narrow stack -> list anchor stays B, selection cleared
        router.didPopCompactSubscriptionDetail()
        XCTAssertTrue(router.subscriptionPath.isEmpty)
        XCTAssertNil(router.selectedSubscriptionID)
        XCTAssertEqual(router.listScrollAnchorID, "B")

        // Expand back to wide -> B must NOT resurrect
        router.handleLayoutTransition(from: .singleStack, to: .threeColumn)
        XCTAssertNil(router.selectedSubscriptionID)
        XCTAssertTrue(router.subscriptionPath.isEmpty)
        XCTAssertEqual(router.listScrollAnchorID, "B")
    }

    @MainActor
    func testNarrowDeepLinkToBThenExpandSelectsSameEntityWithoutDuplicateStack() {
        let router = SceneRouter()
        router.lastColumnMode = .singleStack
        let link = ParsedDeepLink(target: .subscriptionDetail(id: "B"), serverID: "srv-a")

        router.apply(deepLink: link, activeServerID: "srv-a", columnMode: .singleStack)
        XCTAssertEqual(router.selectedTab, .subscriptions)
        XCTAssertEqual(router.selectedSubscriptionID, "B")
        XCTAssertEqual(router.subscriptionPath, [.subscriptionDetail(id: "B")])

        router.handleLayoutTransition(from: .singleStack, to: .twoColumn)
        XCTAssertEqual(router.selectedSubscriptionID, "B")
        XCTAssertTrue(router.subscriptionPath.isEmpty)
    }

    @MainActor
    func testResizeDoesNotMutateTransientModalFlags() {
        let router = SceneRouter()
        router.isShowingFilterSheet = true
        router.isShowingServerPicker = true
        router.handleLayoutTransition(from: .singleStack, to: .twoColumn)
        router.handleLayoutTransition(from: .twoColumn, to: .threeColumn)
        router.handleLayoutTransition(from: .threeColumn, to: .singleStack)
        XCTAssertTrue(router.isShowingFilterSheet)
        XCTAssertTrue(router.isShowingServerPicker)
    }

    @MainActor
    func testMultiWindowSharesProcessLockAndConsumesDeepLinkOnce() async throws {
        let suiteName = "dev.sqdevs.substracker.p8.multiwin.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let creds = InMemoryCredentialStore()
        let bg = InMemoryBackgroundTaskScheduler()
        let identity = AppIdentity(
            bundleIdentifier: "dev.sqdevs.substracker.native.preview",
            appGroupID: "group.dev.sqdevs.substracker.native.preview",
            urlScheme: "substracker-preview",
            bgTaskIdentifier: "dev.sqdevs.substracker.native.preview.refresh",
            marketingVersion: "1.1.0",
            buildNumber: "2002"
        )
        let deps = AppDependencies.makeConfigured(
            identity: identity,
            defaults: defaults,
            credentialStore: creds,
            notificationClient: TestDummyNotifClient(),
            biometricAdapter: FakeBiometricAdapter(available: true, result: .success),
            backgroundScheduler: bg,
            widgetWriter: WidgetWriter(appGroupID: identity.appGroupID, userDefaultsProvider: { defaults }),
            urlSession: StubURLProtocol.makeSession()
        )

        // Second Scene calling performStartupSequenceOnce must NOT reset session or re-register BGTask
        XCTAssertTrue(deps.registerBackgroundRefreshOnLaunch())
        XCTAssertTrue(deps.registerBackgroundRefreshOnLaunch())
        XCTAssertEqual(bg.registeredIdentifiers.count, 1)

        let p = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.invalid", username: "u")
        deps.profileStore.saveProfiles([p])
        deps.profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: Date().addingTimeInterval(36000), expiresInSeconds: 36000))
        _ = await deps.performStartupSequenceOnce()
        guard case .authenticated(_, let stamp1) = await deps.coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }
        _ = await deps.performStartupSequenceOnce()
        guard case .authenticated(_, let stamp2) = await deps.coordinator.currentStatus() else {
            XCTFail("Expected still authenticated")
            return
        }
        XCTAssertEqual(stamp1, stamp2, "Second window startup must not reset active session stamp")

        // Process-level lock locks all windows sharing deps.lockController
        deps.biometricLockEnabled = true
        deps.lockController.handleScenePhase(AppScenePhase.background, isAuthenticated: true, lockEnabled: true, now: Date(timeIntervalSince1970: 1000))
        deps.lockController.handleScenePhase(AppScenePhase.active, isAuthenticated: true, lockEnabled: true, now: Date(timeIntervalSince1970: 1020))
        XCTAssertTrue(deps.lockController.isLocked)
        XCTAssertTrue(deps.lockController.isPrivacyCurtainVisible)

        // External deep link is held while locked, then consumed STRICTLY ONCE after unlock across multiple windows
        let url = URL(string: "substracker-preview://subscription/sub-shared-1?serverId=srv-a")!
        deps.enqueueExternalDeepLink(url, acceptedSchemes: ["substracker-preview"])
        XCTAssertNil(deps.consumePendingDeepLinkIfReady(isAuthenticated: true, activeServerID: "srv-a"), "Locked windows must NOT consume deep links")

        let unlocked = await deps.lockController.unlock(
            expectedStamp: stamp1,
            currentStamp: { stamp1 },
            adapter: deps.biometricAdapter
        )
        XCTAssertTrue(unlocked)
        let winA = deps.consumePendingDeepLinkIfReady(isAuthenticated: true, activeServerID: "srv-a")
        let winB = deps.consumePendingDeepLinkIfReady(isAuthenticated: true, activeServerID: "srv-a")
        XCTAssertNotNil(winA)
        XCTAssertNil(winB, "Second window must not consume the same external deep link")
    }

    @MainActor
    func testIndependentWindowSelectionsAcrossSameAndDifferentSubscriptions() {
        let winA = SceneRouter()
        let winB = SceneRouter()
        winA.selectSubscription("sub-shared-1", in: .threeColumn)
        winB.selectSubscription("sub-2", in: .threeColumn)
        XCTAssertEqual(winA.selectedSubscriptionID, "sub-shared-1")
        XCTAssertEqual(winB.selectedSubscriptionID, "sub-2")

        // Same server, same subscription ID still independent router instances
        winB.selectSubscription("sub-shared-1", in: .twoColumn)
        winA.selectSubscription(nil, in: .threeColumn)
        XCTAssertNil(winA.selectedSubscriptionID)
        XCTAssertEqual(winB.selectedSubscriptionID, "sub-shared-1")

        // Cross-server session change clears both windows independently
        winA.resetForSessionChange()
        winB.resetForSessionChange()
        XCTAssertNil(winA.selectedSubscriptionID)
        XCTAssertNil(winB.selectedSubscriptionID)
    }
}

private final class TestDummyNotifClient: UserNotificationClient, @unchecked Sendable {
    func authorizationStatus() async -> NotificationAuthStatus { .authorized }
    func requestAuthorization() async -> Bool { true }
    func pendingIdentifiers(prefix: String) async -> [String] { [] }
    func add(_ request: LocalNotificationRequest) async throws {}
    func removePending(identifiers: [String]) async {}
}
