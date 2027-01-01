import Foundation

public enum SessionStatus: Equatable, Sendable {
    case loading(errorMessage: String?)
    case unauthenticated(errorMessage: String?)
    case authenticated(profile: ServerProfile, stamp: SessionStamp)
}

public protocol WidgetClearing: Sendable {
    func clearSnapshot() async
}

public protocol IconSyncClearing: Sendable {
    func clearForServer(_ serverID: String) async
}

public actor SessionCoordinator {
    private let profileStore: ProfileStore
    private let credentialStore: CredentialStore
    private let snapshotStore: SnapshotStore
    private let authRepository: AuthRepository
    private let urlSession: URLSession
    private let widgetCleaner: WidgetClearing?
    private let notificationCleaner: NotificationClearing?
    private let legacyRevoker: LegacyCredentialRevoking?
    private var iconCleaner: (any IconSyncClearing)?
    private let nowProvider: @Sendable () -> Date

    private var epoch: Int = 0
    private var sessionMutationGen: Int = 0
    private var committedBootstrapSeq: [SessionStamp: Int] = [:]
    private var committedDashboardSeq: [SessionStamp: Int] = [:]
    private var nextBootstrapTicket: [SessionStamp: Int] = [:]
    private var nextDashboardTicket: [SessionStamp: Int] = [:]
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
        notificationCleaner: NotificationClearing? = nil,
        legacyRevoker: LegacyCredentialRevoking? = nil,
        iconCleaner: (any IconSyncClearing)? = nil,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.profileStore = profileStore
        self.credentialStore = credentialStore
        self.snapshotStore = snapshotStore
        self.authRepository = authRepository
        self.urlSession = urlSession
        self.widgetCleaner = widgetCleaner
        self.notificationCleaner = notificationCleaner
        self.legacyRevoker = legacyRevoker
        self.iconCleaner = iconCleaner
        self.nowProvider = nowProvider
    }

    public func setIconCleaner(_ cleaner: (any IconSyncClearing)?) {
        self.iconCleaner = cleaner
    }

    private func nextMutationGen() -> Int {
        sessionMutationGen += 1
        return sessionMutationGen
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
    public func currentProfile(id: String) -> ServerProfile? {
        profileStore.loadProfiles().first(where: { $0.id == id })
    }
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

    /// Issues a strictly monotonic ticket scoped to `(stamp, bootstrap)` BEFORE the request starts.
    /// Foreground, background, and multi-Scene stores must all obtain tickets here (never timestamps).
    public func issueBootstrapTicket(for stamp: SessionStamp) -> Int? {
        guard case .authenticated(let active, let currentStamp) = status,
              active.id == stamp.serverID,
              currentStamp == stamp else {
            return nil
        }
        let ticket = (nextBootstrapTicket[stamp] ?? 0) + 1
        nextBootstrapTicket[stamp] = ticket
        return ticket
    }

    /// Issues a strictly monotonic ticket scoped to `(stamp, dashboard)` BEFORE the request starts.
    public func issueDashboardTicket(for stamp: SessionStamp) -> Int? {
        guard case .authenticated(let active, let currentStamp) = status,
              active.id == stamp.serverID,
              currentStamp == stamp else {
            return nil
        }
        let ticket = (nextDashboardTicket[stamp] ?? 0) + 1
        nextDashboardTicket[stamp] = ticket
        return ticket
    }

    private func resetRequestSequences(forServerID serverID: String? = nil) {
        if let serverID {
            committedBootstrapSeq = committedBootstrapSeq.filter { $0.key.serverID != serverID }
            committedDashboardSeq = committedDashboardSeq.filter { $0.key.serverID != serverID }
            nextBootstrapTicket = nextBootstrapTicket.filter { $0.key.serverID != serverID }
            nextDashboardTicket = nextDashboardTicket.filter { $0.key.serverID != serverID }
        } else {
            committedBootstrapSeq.removeAll()
            committedDashboardSeq.removeAll()
            nextBootstrapTicket.removeAll()
            nextDashboardTicket.removeAll()
        }
    }

    /// Serialized persistence & validity gate for bootstrap payloads.
    /// Rejects cancelled tasks, stale session stamps, and out-of-order request sequences
    /// before touching SnapshotStore.
    public func commitBootstrap(
        _ payload: BootstrapData,
        for stamp: SessionStamp,
        requestSeq: Int,
        now: Date
    ) -> Bool {
        guard !Task.isCancelled else { return false }
        guard case .authenticated(let active, let currentStamp) = status,
              active.id == stamp.serverID,
              currentStamp == stamp else {
            return false
        }
        let lastSeq = committedBootstrapSeq[stamp] ?? 0
        guard requestSeq > lastSeq else {
            return false
        }
        committedBootstrapSeq[stamp] = requestSeq
        snapshotStore.saveBootstrap(serverID: stamp.serverID, data: payload, now: now)
        return true
    }

    public func currentCommittedBootstrapSeq(for stamp: SessionStamp) -> Int {
        guard case .authenticated(let active, let currentStamp) = status,
              active.id == stamp.serverID,
              currentStamp == stamp else {
            return -1
        }
        return committedBootstrapSeq[stamp] ?? 0
    }

    /// Serialized persistence & validity gate for dashboard stats payloads.
    public func commitDashboard(
        _ stats: DashboardStats,
        for stamp: SessionStamp,
        requestSeq: Int,
        now: Date
    ) -> Bool {
        guard !Task.isCancelled else { return false }
        guard case .authenticated(let active, let currentStamp) = status,
              active.id == stamp.serverID,
              currentStamp == stamp else {
            return false
        }
        let lastSeq = committedDashboardSeq[stamp] ?? 0
        guard requestSeq > lastSeq else {
            return false
        }
        committedDashboardSeq[stamp] = requestSeq
        snapshotStore.saveDashboard(serverID: stamp.serverID, stats: stats, now: now)
        return true
    }

    public func reportStartupDeferred(message: String) {
        _ = nextMutationGen()
        publish(.loading(errorMessage: message))
    }

    public func requireReloginAfterMigration(message: String) {
        _ = nextMutationGen()
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        resetRequestSequences()
        publish(.unauthenticated(errorMessage: message))
    }

    public func restoreSession() async {
        _ = nextMutationGen()
        let profiles = profileStore.loadProfiles()
        let activeID = profileStore.activeServerID()
        let active = activeID.flatMap { id in profiles.first(where: { $0.id == id }) } ?? profiles.first

        guard let active else {
            activeClient?.invalidate()
            activeClient = nil
            resetRequestSequences()
            publish(.unauthenticated(errorMessage: nil))
            return
        }

        do {
            if let session = try credentialStore.readSession(serverID: active.id),
               !session.token.isEmpty {
                let stamp = activateClient(for: active)
                await notificationCleaner?.setActiveSession(serverID: active.id, epoch: stamp.epoch)
                publish(.authenticated(profile: active, stamp: stamp))
            } else {
                activeClient?.invalidate()
                activeClient = nil
                resetRequestSequences()
                publish(.unauthenticated(errorMessage: nil))
            }
        } catch CredentialError.interactionNotAllowed {
            publish(.loading(errorMessage: "设备钥匙串暂时锁定，请解锁后重试（不会清除已保存实例）"))
        } catch {
            publish(.loading(errorMessage: "读取安全存储失败，请重试或返回登录（不会删除已保存实例）"))
        }
    }

    public func fallbackToLogin() {
        _ = nextMutationGen()
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        resetRequestSequences()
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

        let myGen = nextMutationGen()

        let authSession = try await authRepository.login(
            baseURL: normalized,
            username: trimmedUser,
            password: password
        )

        // Reject stale login responses if a newer login/switch/logout started meanwhile.
        guard myGen == sessionMutationGen else {
            throw APIError(message: "登录请求已过期，请重试")
        }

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

        // Persist credential FIRST so a Keychain failure never disturbs activeServerID or profile list.
        try credentialStore.saveSession(serverID: profile.id, session: authSession)

        guard myGen == sessionMutationGen else {
            // Best-effort cleanup if superseded while saving.
            if matched == nil {
                try? credentialStore.clearSession(serverID: profile.id)
            }
            throw APIError(message: "登录请求已过期，请重试")
        }

        profileStore.upsert(profile)
        profileStore.setActiveServerID(profile.id)
        resetRequestSequences()
        await widgetCleaner?.clearSnapshot()
        await notificationCleaner?.invalidateSession()
        await notificationCleaner?.clearAllScheduled()

        guard myGen == sessionMutationGen else {
            throw APIError(message: "登录请求已过期，请重试")
        }

        let stamp = activateClient(for: profile)
        await notificationCleaner?.setActiveSession(serverID: profile.id, epoch: stamp.epoch)
        publish(.authenticated(profile: profile, stamp: stamp))
        return stamp
    }

    /// Keep aliases local. A different host or account gets an isolated identity
    /// so its data, deep links and credentials cannot alias those of the old one.
    public func editProfile(_ original: ServerProfile, name: String, baseURL: String,
                            username: String, password: String) async throws {
        let url = ServerProfile.normalizeBaseUrl(baseURL)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let alias = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let changedIdentity = url != original.baseUrl || user != original.username
        guard currentProfile(id: original.id) == original else {
            throw APIError(message: "实例已变更，请重新打开编辑页")
        }
        guard let parts = URLComponents(string: url), let scheme = parts.scheme, ["https", "http"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, !user.isEmpty else {
            throw APIError(message: "请检查实例网址和用户名")
        }
        guard !profileStore.loadProfiles().contains(where: {
            $0.id != original.id && $0.baseUrl == url && $0.username == user
        }) else { throw APIError(message: "该地址和用户名已保存，请直接切换实例") }
        var profile = original
        profile.name = alias.isEmpty ? host : alias
        if password.isEmpty {
            guard !changedIdentity else { throw APIError(message: "更换地址或用户名需要重新输入登录密码") }
            profileStore.upsert(profile)
            if case .authenticated(let active, let stamp) = status, active.id == profile.id {
                publish(.authenticated(profile: profile, stamp: stamp))
            }
            return
        }
        let generation = sessionMutationGen
        let session = try await authRepository.login(baseURL: url, username: user, password: password)
        guard generation == sessionMutationGen, currentProfile(id: original.id) == original else {
            throw APIError(message: "实例已变更，请重新打开编辑页")
        }
        try Task.checkCancellation()
        if changedIdentity {
            profile = ServerProfile(id: UUID().uuidString.lowercased(), name: profile.name,
                                    baseUrl: url, username: user)
        }
        let active = profileStore.activeServerID() == original.id
        try credentialStore.saveSession(serverID: profile.id, session: session)
        if active { activeClient?.invalidate() }
        profileStore.saveProfiles(profileStore.loadProfiles().map { $0.id == original.id ? profile : $0 })
        if changedIdentity {
            try? credentialStore.clearSession(serverID: original.id)
            snapshotStore.clear(serverID: original.id)
            await iconCleaner?.clearForServer(original.id)
            resetRequestSequences(forServerID: original.id)
        }
        legacyRevoker?.revokeLegacyCredentials(serverID: original.id)
        if active { await switchServer(to: profile) }
    }

    public func switchServer(to profile: ServerProfile) async {
        let myGen = nextMutationGen()
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        resetRequestSequences()
        profileStore.setActiveServerID(profile.id)
        await widgetCleaner?.clearSnapshot()
        await notificationCleaner?.invalidateSession()
        await notificationCleaner?.clearAllScheduled()

        // If logout/remove/another switch happened during widget clear, abort.
        guard myGen == sessionMutationGen else { return }

        do {
            if let session = try credentialStore.readSession(serverID: profile.id),
               !session.token.isEmpty {
                let stamp = activateClient(for: profile)
                await notificationCleaner?.setActiveSession(serverID: profile.id, epoch: stamp.epoch)
                publish(.authenticated(profile: profile, stamp: stamp))
            } else {
                publish(.unauthenticated(errorMessage: nil))
            }
        } catch {
            publish(.unauthenticated(errorMessage: "读取目标实例凭证失败，请重新登录"))
        }
    }

    public func removeServer(id serverID: String) async {
        let myGen = nextMutationGen()
        let wasActive = currentActiveProfile()?.id == serverID
        if wasActive {
            activeClient?.invalidate()
            activeClient = nil
            epoch += 1
        }
        resetRequestSequences(forServerID: serverID)
        profileStore.delete(serverID: serverID)
        try? credentialStore.clearSession(serverID: serverID)
        legacyRevoker?.revokeLegacyCredentials(serverID: serverID)
        snapshotStore.clear(serverID: serverID)
        await iconCleaner?.clearForServer(serverID)

        if wasActive {
            await widgetCleaner?.clearSnapshot()
            await notificationCleaner?.invalidateSession()
            await notificationCleaner?.clearAllScheduled()
            guard myGen == sessionMutationGen else { return }
            await restoreSession()
        }
    }

    public func logout() async {
        _ = nextMutationGen()
        let active = currentActiveProfile()
        let client = activeClient
        activeClient = nil
        epoch += 1
        resetRequestSequences()
        client?.invalidate()

        var preLogoutToken: String?
        if let active {
            preLogoutToken = (try? credentialStore.readSession(serverID: active.id))?.token
            try? credentialStore.clearSession(serverID: active.id)
            legacyRevoker?.revokeLegacyCredentials(serverID: active.id)
            snapshotStore.clear(serverID: active.id)
        }
        await widgetCleaner?.clearSnapshot()
        await notificationCleaner?.invalidateSession()
        await notificationCleaner?.clearAllScheduled()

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
        _ = nextMutationGen()
        activeClient?.invalidate()
        activeClient = nil
        epoch += 1
        resetRequestSequences()
        await widgetCleaner?.clearSnapshot()
        await notificationCleaner?.invalidateSession()
        await notificationCleaner?.clearAllScheduled()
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
