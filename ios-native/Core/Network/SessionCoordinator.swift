import Foundation

public enum SessionStatus: Equatable, Sendable {
    case loading(errorMessage: String?)
    case unauthenticated(errorMessage: String?)
    case authenticated(profile: ServerProfile, stamp: SessionStamp)
}

public protocol WidgetClearing: Sendable {
    func clearSnapshot() async
}

public actor SessionCoordinator {
    private let profileStore: ProfileStore
    private let credentialStore: CredentialStore
    private let snapshotStore: SnapshotStore
    private let authRepository: AuthRepository
    private let urlSession: URLSession
    private let widgetCleaner: WidgetClearing?
    private let nowProvider: @Sendable () -> Date

    private var epoch: Int = 0
    private var activeClient: APIClient?
    private var status: SessionStatus = .loading(errorMessage: nil)
    private var continuations: [UUID: AsyncStream<SessionStatus>.Continuation] = [:]

    public init(
        profileStore: ProfileStore,
        credentialStore: CredentialStore,
        snapshotStore: SnapshotStore,
        authRepository: AuthRepository,
        urlSession: URLSession = .shared,
        widgetCleaner: WidgetClearing? = nil,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.profileStore = profileStore
        self.credentialStore = credentialStore
        self.snapshotStore = snapshotStore
        self.authRepository = authRepository
        self.urlSession = urlSession
        self.widgetCleaner = widgetCleaner
        self.nowProvider = nowProvider
    }

    public func updates() -> AsyncStream<SessionStatus> {
        let id = UUID()
        let current = status
        return AsyncStream { continuation in
            continuation.yield(current)
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id) }
            }
        }
    }

    private func removeContinuation(_ id: UUID) {
        continuations.removeValue(forKey: id)
    }

    private func publish(_ next: SessionStatus) {
        status = next
        for cont in continuations.values {
            cont.yield(next)
        }
    }

    public func currentStatus() -> SessionStatus { status }
    public func currentProfiles() -> [ServerProfile] { profileStore.loadProfiles() }
    public func currentClient() -> APIClient? { activeClient }

    public func currentActiveProfile() -> ServerProfile? {
        if case .authenticated(let profile, _) = status { return profile }
        let profiles = profileStore.loadProfiles()
        if let id = profileStore.activeServerID(),
           let found = profiles.first(where: { $0.id == id }) {
            return found
        }
        return profiles.first
    }

    public func isCurrent(stamp: SessionStamp) -> Bool {
        if case .authenticated(_, let current) = status {
            return current == stamp
        }
        return false
    }

    public func restoreSession() async {
        let profiles = profileStore.loadProfiles()
        let activeID = profileStore.activeServerID()
        let active = activeID.flatMap { id in profiles.first(where: { $0.id == id }) } ?? profiles.first

        guard let active else {
            activeClient?.invalidate()
            activeClient = nil
            publish(.unauthenticated(errorMessage: nil))
            return
        }

        do {
            if let session = try credentialStore.readSession(serverID: active.id),
               !session.token.isEmpty {
                let stamp = activateClient(for: active)
                publish(.authenticated(profile: active, stamp: stamp))
            } else {
                activeClient?.invalidate()
                activeClient = nil
                publish(.unauthenticated(errorMessage: nil))
            }
        } catch CredentialError.interactionNotAllowed {
            publish(.loading(errorMessage: "设备钥匙串暂时锁定，请解锁后重试（不会清除已保存实例）"))
        } catch {
            publish(.loading(errorMessage: "读取安全存储失败，请重试或返回登录（不会删除已保存实例）"))
        }
    }

    public func fallbackToLogin() {
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        publish(.unauthenticated(errorMessage: nil))
    }

    public func login(baseURL: String, username: String, password: String, alias: String?) async throws -> SessionStamp {
        let normalized = ServerProfile.normalizeBaseUrl(baseURL)
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty,
              let url = URL(string: normalized),
              let host = url.host, !host.isEmpty else {
            throw APIError(message: "请输入合法的服务器地址（如 https://sub.example.com）")
        }
        guard !trimmedUser.isEmpty, !password.isEmpty else {
            throw APIError(message: "请完整填写用户名和密码")
        }

        let authSession = try await authRepository.login(
            baseURL: normalized,
            username: trimmedUser,
            password: password
        )

        let existing = profileStore.loadProfiles()
        let matched = existing.first(where: { $0.baseUrl == normalized && $0.username == trimmedUser })
        let aliasTrimmed = alias?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = !aliasTrimmed.isEmpty ? aliasTrimmed : (matched?.name.isEmpty == false ? matched!.name : host)
        let profile = ServerProfile(
            id: matched?.id ?? UUID().uuidString.lowercased(),
            name: name,
            baseUrl: normalized,
            username: trimmedUser,
            lastSyncedAt: matched?.lastSyncedAt
        )

        // Persist new server without disturbing existing servers.
        profileStore.upsert(profile)
        profileStore.setActiveServerID(profile.id)
        try credentialStore.saveSession(serverID: profile.id, session: authSession)

        await widgetCleaner?.clearSnapshot()
        let stamp = activateClient(for: profile)
        publish(.authenticated(profile: profile, stamp: stamp))
        return stamp
    }

    public func switchServer(to profile: ServerProfile) async {
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        profileStore.setActiveServerID(profile.id)
        await widgetCleaner?.clearSnapshot()

        do {
            if let session = try credentialStore.readSession(serverID: profile.id),
               !session.token.isEmpty {
                let stamp = activateClient(for: profile)
                publish(.authenticated(profile: profile, stamp: stamp))
            } else {
                publish(.unauthenticated(errorMessage: nil))
            }
        } catch {
            publish(.unauthenticated(errorMessage: "读取目标实例凭证失败，请重新登录"))
        }
    }

    public func removeServer(id serverID: String) async {
        let wasActive = currentActiveProfile()?.id == serverID
        if wasActive {
            activeClient?.invalidate()
            activeClient = nil
            epoch += 1
            await widgetCleaner?.clearSnapshot()
        }
        profileStore.delete(serverID: serverID)
        try? credentialStore.clearSession(serverID: serverID)
        snapshotStore.clear(serverID: serverID)

        if wasActive {
            await restoreSession()
        }
    }

    public func logout() async {
        let active = currentActiveProfile()
        let client = activeClient
        activeClient = nil
        epoch += 1
        client?.invalidate()

        var preLogoutToken: String?
        if let active {
            preLogoutToken = (try? credentialStore.readSession(serverID: active.id))?.token
            try? credentialStore.clearSession(serverID: active.id)
        }
        await widgetCleaner?.clearSnapshot()

        // Always complete local logout even if remote request fails.
        publish(.unauthenticated(errorMessage: nil))
        if let client {
            await authRepository.logout(client: client, preLogoutToken: preLogoutToken)
        }
    }

    private func handleUnauthorized(serverID: String, stamp: SessionStamp) async {
        guard case .authenticated(let active, let currentStamp) = status,
              active.id == serverID,
              currentStamp == stamp else {
            return
        }
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        await widgetCleaner?.clearSnapshot()
        publish(.unauthenticated(errorMessage: "登录已过期，请重新登录"))
    }

    private func activateClient(for profile: ServerProfile) -> SessionStamp {
        activeClient?.invalidate()
        epoch += 1
        let assignedEpoch = epoch
        let client = APIClient(
            serverID: profile.id,
            baseURL: profile.baseUrl,
            tokenStore: credentialStore,
            session: urlSession,
            epoch: assignedEpoch,
            nowProvider: nowProvider,
            onUnauthorized: { [weak self] serverID, stamp in
                await self?.handleUnauthorized(serverID: serverID, stamp: stamp)
            }
        )
        activeClient = client
        return SessionStamp(serverID: profile.id, epoch: assignedEpoch)
    }
}
