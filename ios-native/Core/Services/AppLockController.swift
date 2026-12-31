import Combine
import Foundation

public enum AppScenePhase: Equatable, Sendable {
    case active
    case inactive
    case background
}

@MainActor
public final class AppLockController: ObservableObject {
    public static let defaultSceneID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    @Published public private(set) var isPrivacyCurtainVisible: Bool = false
    @Published public private(set) var requiresColdUnlock = false
    @Published public private(set) var isLocked: Bool = false
    @Published public private(set) var isAuthenticating: Bool = false
    @Published public private(set) var isLoggingOut: Bool = false
    @Published public private(set) var lockMessage: String?
    @Published public private(set) var lockEpisode: Int = 0
    @Published public private(set) var isRetryRequired: Bool = false
    @Published public private(set) var inactiveOrBackgroundSceneIDs: Set<UUID> = []

    public private(set) var autoAttemptedEpisode: Int?
    public private(set) var authCallCount: Int = 0

    public let backgroundGraceSeconds: TimeInterval
    private var visibleSceneIDs: Set<UUID> = []
    private var backgroundedAt: Date?
    private var activeAuthAttemptID: UUID?
    private var activeAuthStamp: SessionStamp?
    private var pendingUnlockReveal = false

    public init(backgroundGraceSeconds: TimeInterval = 5.0) {
        self.backgroundGraceSeconds = backgroundGraceSeconds
    }

    public func isCurtainVisible(for sceneID: UUID) -> Bool {
        inactiveOrBackgroundSceneIDs.contains(sceneID) || isLocked || isLoggingOut
    }

    public func isSceneActive(_ sceneID: UUID) -> Bool {
        visibleSceneIDs.contains(sceneID) && !inactiveOrBackgroundSceneIDs.contains(sceneID)
    }

    public func onColdLaunch(lockEnabled: Bool) {
        if lockEnabled {
            backgroundedAt = nil
            pendingUnlockReveal = false
            lockEpisode += 1
            autoAttemptedEpisode = nil
            isRetryRequired = false
            requiresColdUnlock = true
            isLocked = true
            isPrivacyCurtainVisible = true
            lockMessage = nil
        }
    }

    public func handleScenePhase(
        _ phase: AppScenePhase,
        sceneID: UUID = AppLockController.defaultSceneID,
        isAuthenticated: Bool,
        lockEnabled: Bool,
        now: Date
    ) {
        switch phase {
        case .inactive:
            // Always mask this scene immediately regardless of lockEnabled or auth state.
            // Never start the background grace timer or invalidate an in-flight auth prompt on .inactive.
            inactiveOrBackgroundSceneIDs.insert(sceneID)
            updateGlobalCurtainFlag()

        case .background:
            // Always mask this scene immediately regardless of lockEnabled or auth state.
            inactiveOrBackgroundSceneIDs.insert(sceneID)
            visibleSceneIDs.remove(sceneID)
            updateGlobalCurtainFlag()

            // Truly entering background invalidates any in-flight auth attempt so a stale success
            // can never unlock content after leaving the app.
            if visibleSceneIDs.isEmpty && isAuthenticating {
                activeAuthAttemptID = nil
                activeAuthStamp = nil
                isAuthenticating = false
                pendingUnlockReveal = false
                if lockEnabled && isAuthenticated {
                    isLocked = true
                    isRetryRequired = false
                    autoAttemptedEpisode = nil
                    lockMessage = nil
                }
            }

            // Record background timestamp ONLY once the last visible scene has left the foreground.
            if lockEnabled && isAuthenticated && visibleSceneIDs.isEmpty && !isLocked && !isAuthenticating && backgroundedAt == nil {
                backgroundedAt = now
            }

        case .active:
            visibleSceneIDs.insert(sceneID)
            inactiveOrBackgroundSceneIDs.remove(sceneID)

            // Scene activation may run before the restored session reaches this scene.
            // Restoration is not an authentication event and must never unlock the app.
            if isLoggingOut {
                backgroundedAt = nil
                updateGlobalCurtainFlag()
                return
            }

            if pendingUnlockReveal {
                pendingUnlockReveal = false
                backgroundedAt = nil
                requiresColdUnlock = false
                isLocked = false
                isRetryRequired = false
                lockMessage = nil
                updateGlobalCurtainFlag()
                return
            }

            if isLocked && lockEnabled {
                backgroundedAt = nil
                updateGlobalCurtainFlag()
                return
            }

            if lockEnabled && isAuthenticated {
                if let bg = backgroundedAt, now.timeIntervalSince(bg) > backgroundGraceSeconds {
                    lockEpisode += 1
                    autoAttemptedEpisode = nil
                    isRetryRequired = false
                    isLocked = true
                    lockMessage = nil
                }
            } else {
                isLocked = false
                isRetryRequired = false
                lockMessage = nil
            }
            backgroundedAt = nil
            updateGlobalCurtainFlag()
        }
    }

    public func onSessionInvalidated() {
        backgroundedAt = nil
        pendingUnlockReveal = false
        requiresColdUnlock = false
        activeAuthAttemptID = nil
        activeAuthStamp = nil
        autoAttemptedEpisode = nil
        isRetryRequired = false
        if !isLoggingOut {
            isLocked = false
            lockMessage = nil
            updateGlobalCurtainFlag()
        }
    }

    @discardableResult
    public func requestAutomaticUnlockIfNeeded(
        isSceneActive: Bool,
        isAuthenticated: Bool,
        lockEnabled: Bool,
        expectedStamp: SessionStamp?,
        currentStamp: @escaping @MainActor () -> SessionStamp?,
        adapter: BiometricAuthAdapter
    ) async -> Bool {
        guard isSceneActive,
              isAuthenticated,
              lockEnabled,
              isLocked,
              !isLoggingOut,
              !isAuthenticating,
              autoAttemptedEpisode != lockEpisode else {
            return false
        }
        // Mark BEFORE awaiting so concurrent scene/session callbacks never double-fire.
        autoAttemptedEpisode = lockEpisode
        return await unlock(
            expectedStamp: expectedStamp,
            currentStamp: currentStamp,
            adapter: adapter
        )
    }

    @discardableResult
    public func unlock(
        expectedStamp: SessionStamp?,
        currentStamp: @escaping @MainActor () -> SessionStamp?,
        adapter: BiometricAuthAdapter
    ) async -> Bool {
        guard !isAuthenticating, !isLoggingOut else { return false }
        guard let expectedStamp else {
            isLocked = true
            isRetryRequired = true
            lockMessage = "当前会话无效，请重新登录"
            updateGlobalCurtainFlag()
            return false
        }

        let attemptID = UUID()
        activeAuthAttemptID = attemptID
        activeAuthStamp = expectedStamp
        isAuthenticating = true
        isRetryRequired = false
        lockMessage = nil
        authCallCount += 1

        let res = await adapter.authenticate(reason: "验证身份以解锁 SubsTracker")

        // Reject stale auth callbacks if cancelled, backgrounded, logged out, or session changed mid-prompt.
        guard activeAuthAttemptID == attemptID,
              activeAuthStamp == expectedStamp,
              !isLoggingOut,
              currentStamp() == expectedStamp else {
            if activeAuthAttemptID == attemptID {
                activeAuthAttemptID = nil
                activeAuthStamp = nil
                isAuthenticating = false
            }
            return false
        }
        activeAuthAttemptID = nil
        activeAuthStamp = nil
        isAuthenticating = false

        switch res {
        case .success:
            backgroundedAt = nil
            requiresColdUnlock = false
            isRetryRequired = false
            lockMessage = nil
            if !visibleSceneIDs.isEmpty && !inactiveOrBackgroundSceneIDs.isEmpty &&
                visibleSceneIDs.isSubset(of: inactiveOrBackgroundSceneIDs) {
                // Auth prompt may briefly keep the scene .inactive; reveal once .active returns.
                pendingUnlockReveal = true
                updateGlobalCurtainFlag()
            } else {
                isLocked = false
                updateGlobalCurtainFlag()
            }
            return true
        case .cancelled(let msg), .unavailable(let msg), .failed(let msg):
            isLocked = true
            isRetryRequired = true
            lockMessage = msg
            updateGlobalCurtainFlag()
            return false
        }
    }

    /// Keeps the privacy/lock shield visible until the async logout finishes completely.
    public func performLockedLogout(_ logoutAction: () async -> Void) async {
        guard !isLoggingOut else { return }
        isLoggingOut = true
        isPrivacyCurtainVisible = true
        pendingUnlockReveal = false
        activeAuthAttemptID = nil
        activeAuthStamp = nil
        isAuthenticating = false
        await logoutAction()
        requiresColdUnlock = false
        isLocked = false
        isRetryRequired = false
        autoAttemptedEpisode = nil
        isLoggingOut = false
        lockMessage = nil
        backgroundedAt = nil
        updateGlobalCurtainFlag()
    }

    private func updateGlobalCurtainFlag() {
        isPrivacyCurtainVisible = isLocked || isLoggingOut || !inactiveOrBackgroundSceneIDs.isEmpty
    }
}
