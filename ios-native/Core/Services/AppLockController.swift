import Combine
import Foundation

public enum AppScenePhase: Equatable, Sendable {
    case active
    case inactive
    case background
}

@MainActor
public final class AppLockController: ObservableObject {
    @Published public private(set) var isPrivacyCurtainVisible: Bool = false
    @Published public private(set) var requiresColdUnlock = false
    @Published public private(set) var isLocked: Bool = false
    @Published public private(set) var isAuthenticating: Bool = false
    @Published public private(set) var isLoggingOut: Bool = false
    @Published public private(set) var lockMessage: String?

    public let backgroundGraceSeconds: TimeInterval
    private var backgroundedAt: Date?
    private var activeAuthAttemptID: UUID?
    private var activeAuthStamp: SessionStamp?

    public init(backgroundGraceSeconds: TimeInterval = 5.0) {
        self.backgroundGraceSeconds = backgroundGraceSeconds
    }

    public func onColdLaunch(lockEnabled: Bool) {
        if lockEnabled {
            backgroundedAt = nil
            requiresColdUnlock = true
            isLocked = true
            isPrivacyCurtainVisible = true
        }
    }

    public func handleScenePhase(
        _ phase: AppScenePhase,
        isAuthenticated: Bool,
        lockEnabled: Bool,
        now: Date
    ) {
        switch phase {
        case .inactive:
            if lockEnabled && isAuthenticated {
                isPrivacyCurtainVisible = true
            }
        case .background:
            if lockEnabled && isAuthenticated {
                isPrivacyCurtainVisible = true
                if !isLocked && !isAuthenticating && backgroundedAt == nil {
                    backgroundedAt = now
                }
            }
        case .active:
            // Scene activation may run before the restored session reaches this scene.
            // Restoration is not an authentication event and must never unlock the app.
            if isLocked && lockEnabled {
                backgroundedAt = nil
                isPrivacyCurtainVisible = true
                return
            }
            if isLoggingOut {
                isPrivacyCurtainVisible = true
                backgroundedAt = nil
                return
            }
            if lockEnabled && isAuthenticated {
                if let bg = backgroundedAt, now.timeIntervalSince(bg) > backgroundGraceSeconds {
                    isLocked = true
                    isPrivacyCurtainVisible = true
                    lockMessage = "后台超过 \(Int(backgroundGraceSeconds)) 秒，请重新验证身份"
                } else {
                    isPrivacyCurtainVisible = false
                }
            } else {
                isLocked = false
                isPrivacyCurtainVisible = false
                lockMessage = nil
            }
            backgroundedAt = nil
        }
    }

    public func onSessionInvalidated() {
        backgroundedAt = nil
        requiresColdUnlock = false
        activeAuthAttemptID = nil
        activeAuthStamp = nil
        if !isLoggingOut {
            isLocked = false
            isPrivacyCurtainVisible = false
            lockMessage = nil
        }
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
            isPrivacyCurtainVisible = true
            lockMessage = "当前会话无效，请重新登录"
            return false
        }

        let attemptID = UUID()
        activeAuthAttemptID = attemptID
        activeAuthStamp = expectedStamp
        isAuthenticating = true

        let res = await adapter.authenticate(reason: "验证身份以解锁 SubsTracker")
        isAuthenticating = false

        // Reject stale auth callbacks if cancelled, logged out, or session changed mid-prompt.
        guard activeAuthAttemptID == attemptID,
              activeAuthStamp == expectedStamp,
              !isLoggingOut,
              currentStamp() == expectedStamp else {
            return false
        }
        activeAuthAttemptID = nil
        activeAuthStamp = nil

        switch res {
        case .success:
            backgroundedAt = nil
            requiresColdUnlock = false
            isLocked = false
            isPrivacyCurtainVisible = false
            lockMessage = nil
            return true
        case .cancelled(let msg), .unavailable(let msg), .failed(let msg):
            isLocked = true
            isPrivacyCurtainVisible = true
            lockMessage = msg
            return false
        }
    }

    /// Keeps the privacy/lock shield visible until the async logout finishes completely.
    public func performLockedLogout(_ logoutAction: () async -> Void) async {
        guard !isLoggingOut else { return }
        isLoggingOut = true
        isPrivacyCurtainVisible = true
        activeAuthAttemptID = nil
        activeAuthStamp = nil
        await logoutAction()
        requiresColdUnlock = false
        isLocked = false
        isPrivacyCurtainVisible = false
        isLoggingOut = false
        lockMessage = nil
        backgroundedAt = nil
    }
}
