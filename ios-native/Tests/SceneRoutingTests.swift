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

    func testCrossWindowInFlightRenewSingleFlightAndServerIsolation() {
        let tracker = PendingUnknownWriteTracker()
        let stampA = SessionStamp(serverID: "srv-a", epoch: 1)
        let stampB = SessionStamp(serverID: "srv-b", epoch: 1)

        // Window A starts renew on srv-a / sub-1
        XCTAssertTrue(tracker.beginInFlightRenew(stamp: stampA, subscriptionID: "sub-1"))
        // Window B cannot concurrently renew same (srv-a, sub-1)
        XCTAssertFalse(tracker.beginInFlightRenew(stamp: stampA, subscriptionID: "sub-1"))
        // Different subscription on same server is NOT blocked
        XCTAssertTrue(tracker.beginInFlightRenew(stamp: stampA, subscriptionID: "sub-2"))
        // Same subscription ID on different server is NOT blocked
        XCTAssertTrue(tracker.beginInFlightRenew(stamp: stampB, subscriptionID: "sub-1"))

        // Releasing Window A allows subsequent attempt
        tracker.endInFlightRenew(stamp: stampA, subscriptionID: "sub-1")
        XCTAssertTrue(tracker.beginInFlightRenew(stamp: stampA, subscriptionID: "sub-1"))

        tracker.clearAll()
        XCTAssertTrue(tracker.beginInFlightRenew(stamp: stampA, subscriptionID: "sub-1"))
    }

    func testCrossWindowUnknownRenewBlocksSameSubscriptionOnly() {
        let tracker = PendingUnknownWriteTracker()
        let stampA = SessionStamp(serverID: "srv-a", epoch: 1)
        let stampB = SessionStamp(serverID: "srv-b", epoch: 1)
        let sub1 = Subscription(
            id: "sub-1", name: "Sub 1", subscriptionMode: "cycle",
            customType: "", category: "", startDate: nil, expiryDate: "2027-01-01T00:00:00Z",
            periodValue: 1, periodUnit: "month", endOfMonth: false,
            notes: "", amount: 10, currency: "CNY", paymentHistory: [],
            isActive: true, autoRenew: true, useLunar: false, reminderRules: []
        )
        let sub2 = Subscription(
            id: "sub-2", name: "Sub 2", subscriptionMode: "cycle",
            customType: "", category: "", startDate: nil, expiryDate: "2027-01-01T00:00:00Z",
            periodValue: 1, periodUnit: "month", endOfMonth: false,
            notes: "", amount: 20, currency: "CNY", paymentHistory: [],
            isActive: true, autoRenew: true, useLunar: false, reminderRules: []
        )

        tracker.recordUnknownRenew(
            stamp: stampA,
            subscriptionID: sub1.id,
            baselineExpiry: sub1.expiryDate,
            baselineAmount: sub1.amount,
            baselinePaymentIDs: [],
            info: UnknownWriteInfo(message: "网络中断", status: .unverified)
        )

        let guardWinBSub1 = RenewSubmissionGuard(subscription: sub1, stamp: stampA, tracker: tracker)
        XCTAssertFalse(guardWinBSub1.canSubmit, "Window B must be blocked by unknown renew on same (server, subID)")

        let guardWinBSub2 = RenewSubmissionGuard(subscription: sub2, stamp: stampA, tracker: tracker)
        XCTAssertTrue(guardWinBSub2.canSubmit, "Different subscription on same server must remain unblocked")

        let guardServerBSub1 = RenewSubmissionGuard(subscription: sub1, stamp: stampB, tracker: tracker)
        XCTAssertTrue(guardServerBSub1.canSubmit, "Same subscription ID on different server must remain unblocked")
    }

    @MainActor
    func testMultiSceneGraceTimerStartsOnlyWhenLastVisibleSceneLeaves() {
        let controller = AppLockController(backgroundGraceSeconds: 5.0)
        let winA = UUID()
        let winB = UUID()
        let t0 = Date(timeIntervalSince1970: 3_000)

        controller.handleScenePhase(.active, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0)
        controller.handleScenePhase(.active, sceneID: winB, isAuthenticated: true, lockEnabled: true, now: t0)

        // Window A backgrounds while Window B stays active -> A masked, app NOT locked, timer NOT started
        controller.handleScenePhase(.background, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0)
        XCTAssertTrue(controller.isCurtainVisible(for: winA))
        XCTAssertFalse(controller.isCurtainVisible(for: winB))

        // Window A returns after 10s while Window B stayed active -> still unlocked
        controller.handleScenePhase(.active, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(10))
        XCTAssertFalse(controller.isLocked)

        // Both leave -> timer starts on last visible scene leaving
        controller.handleScenePhase(.background, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(12))
        controller.handleScenePhase(.background, sceneID: winB, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(14))
        controller.handleScenePhase(.active, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(18))
        XCTAssertFalse(controller.isLocked, "Only 4s since last visible scene left")

        controller.handleScenePhase(.background, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(20))
        controller.handleScenePhase(.active, sceneID: winA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(26))
        XCTAssertTrue(controller.isLocked, "6s since last visible scene left must lock")
    }
}

private final class TestDummyNotifClient: UserNotificationClient, @unchecked Sendable {
    func authorizationStatus() async -> NotificationAuthStatus { .authorized }
    func requestAuthorization() async -> Bool { true }
    func pendingIdentifiers(prefix: String) async -> [String] { [] }
    func add(_ request: LocalNotificationRequest) async throws {}
    func removePending(identifiers: [String]) async {}
}
