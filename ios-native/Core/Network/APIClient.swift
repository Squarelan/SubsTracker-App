import Foundation

public struct SessionStamp: Equatable, Hashable, Sendable {
    public let serverID: String
    public let epoch: Int

    public init(serverID: String, epoch: Int) {
        self.serverID = serverID
        self.epoch = epoch
    }
}

public final class APIClient: @unchecked Sendable {
    public let serverID: String
    public let baseURL: String
    public let tokenStore: CredentialStore
    public let session: URLSession
    public let onUnauthorized: (@Sendable (String, SessionStamp) async -> Void)?
    private let nowProvider: @Sendable () -> Date

    private let lock = NSLock()
    private var epoch: Int
    private var tokenRevision: Int = 0
    private var invalidated = false
    private let refreshGate = RefreshGate()

    public init(
        serverID: String,
        baseURL: String,
        tokenStore: CredentialStore,
        session: URLSession = .shared,
        epoch: Int = 1,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        onUnauthorized: (@Sendable (String, SessionStamp) async -> Void)? = nil
    ) {
        self.serverID = serverID
        self.baseURL = ServerProfile.normalizeBaseUrl(baseURL)
        self.tokenStore = tokenStore
        self.session = session
        self.epoch = epoch
        self.nowProvider = nowProvider
        self.onUnauthorized = onUnauthorized
    }

    public var currentStamp: SessionStamp {
        lock.lock()
        defer { lock.unlock() }
        return SessionStamp(serverID: serverID, epoch: epoch)
    }

    public var currentRevision: Int {
        lock.lock()
        defer { lock.unlock() }
        return tokenRevision
    }

    public func invalidate() {
        lock.lock()
        invalidated = true
        epoch += 1
        tokenRevision += 1
        lock.unlock()
    }

    public func commitRotatedSession(_ rotated: AuthSession) throws {
        lock.lock()
        guard !invalidated else {
            lock.unlock()
            return
        }
        tokenRevision += 1
        lock.unlock()
        try tokenStore.saveSession(serverID: serverID, session: rotated)
    }

    public func sendData(
        method: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        headers: [String: String] = [:],
        skipAuth: Bool = false,
        skipRefresh: Bool = false,
        timeout: TimeInterval = 20
    ) async throws -> (Data, HTTPURLResponse) {
        let url = try Endpoint.buildURL(baseURL: baseURL, path: path, queryItems: queryItems)
        let capturedState = lock.withLock { (epoch: epoch, revision: tokenRevision, invalidated: invalidated) }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: SubscriptionModesContract.headerName)
        if body != nil && headers["Content-Type"] == nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }

        var usedToken: String?
        if !skipAuth && Endpoint.sameOrigin(url, baseURL: baseURL) {
            if let preset = headers["Authorization"], !preset.isEmpty {
                usedToken = preset.replacingOccurrences(of: "Bearer ", with: "")
            } else if let authSession = try? tokenStore.readSession(serverID: serverID), !authSession.token.isEmpty {
                usedToken = authSession.token
                request.setValue("Bearer \(authSession.token)", forHTTPHeaderField: "Authorization")
                if !skipRefresh && authSession.needsRefresh(now: nowProvider()) && !capturedState.invalidated && path != "/api/logout" && path != "/api/auth/refresh" {
                    let tokenSnapshot = authSession.token
                    let epochSnapshot = capturedState.epoch
                    let revSnapshot = capturedState.revision
                    Task.detached { [weak self] in
                        await self?.performSingleFlightRefresh(
                            currentToken: tokenSnapshot,
                            capturedEpoch: epochSnapshot,
                            capturedRevision: revSnapshot
                        )
                    }
                }
            }
        }
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            if urlError.code == .cancelled {
                throw CancellationError()
            }
            let isTLS = urlError.code == .serverCertificateUntrusted ||
                urlError.code == .serverCertificateHasBadDate ||
                urlError.code == .serverCertificateNotYetValid ||
                urlError.code == .serverCertificateHasUnknownRoot ||
                urlError.code == .secureConnectionFailed
            if isTLS {
                throw APIError(message: "TLS 证书校验失败，已拒绝连接（不支持跳过校验）", isNetworkError: true, isTLSError: true)
            }
            throw APIError(message: "网络连接失败，请检查服务器地址与网络状态", isNetworkError: true)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "服务器返回了无效响应")
        }

        if http.statusCode == 401 && path != "/api/login" && path != "/api/logout" {
            let shouldNotify = shouldAcceptUnauthorized(
                requestToken: usedToken,
                capturedEpoch: capturedState.epoch
            )
            if shouldNotify {
                try? tokenStore.clearSession(serverID: serverID)
                let newStamp = lock.withLock { () -> SessionStamp in
                    epoch += 1
                    tokenRevision += 1
                    return SessionStamp(serverID: serverID, epoch: capturedState.epoch)
                }
                if let onUnauthorized {
                    await onUnauthorized(serverID, newStamp)
                }
            }
        }

        if !(200...299).contains(http.statusCode) {
            throw mapHTTPError(status: http.statusCode, data: data)
        }
        return (data, http)
    }

    public func refreshNow() async -> AuthSession? {
        let snap = lock.withLock { (epoch: epoch, revision: tokenRevision, invalidated: invalidated) }
        guard !snap.invalidated,
              let session = try? tokenStore.readSession(serverID: serverID),
              !session.token.isEmpty else {
            return nil
        }
        return await performSingleFlightRefresh(
            currentToken: session.token,
            capturedEpoch: snap.epoch,
            capturedRevision: snap.revision
        )
    }

    @discardableResult
    private func performSingleFlightRefresh(
        currentToken: String,
        capturedEpoch: Int,
        capturedRevision: Int
    ) async -> AuthSession? {
        await refreshGate.run { [weak self] in
            guard let self else { return nil }
            // Double-check inside the single-flight gate so queued concurrent callers
            // never fire a second /api/auth/refresh after the leader already rotated the token.
            let stillNeedsRefresh: Bool = self.lock.withLock {
                guard !self.invalidated,
                      self.epoch == capturedEpoch,
                      self.tokenRevision == capturedRevision else {
                    return false
                }
                guard let latest = try? self.tokenStore.readSession(serverID: self.serverID),
                      latest.token == currentToken else {
                    return false
                }
                return true
            }
            guard stillNeedsRefresh else { return nil }
            do {
                let (data, _) = try await self.sendData(
                    method: "POST",
                    path: "/api/auth/refresh",
                    headers: ["Authorization": "Bearer \(currentToken)"],
                    skipRefresh: true,
                    timeout: 15
                )
                guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      obj["success"] as? Bool == true,
                      let newToken = obj["token"] as? String,
                      !newToken.isEmpty else {
                    return nil
                }
                let rotated = AuthSession.fromJSON(obj, now: self.nowProvider())
                let accepted: Bool = self.lock.withLock {
                    guard !self.invalidated,
                          self.epoch == capturedEpoch,
                          self.tokenRevision == capturedRevision else {
                        return false
                    }
                    guard let latest = try? self.tokenStore.readSession(serverID: self.serverID),
                          latest.token == currentToken else {
                        return false
                    }
                    try? self.tokenStore.saveSession(serverID: self.serverID, session: rotated)
                    self.tokenRevision += 1
                    return true
                }
                return accepted ? rotated : nil
            } catch {
                // Network errors during silent refresh keep active session alive.
                return nil
            }
        }
    }

    private func shouldAcceptUnauthorized(requestToken: String?, capturedEpoch: Int) -> Bool {
        lock.withLock {
            guard !invalidated, epoch == capturedEpoch else { return false }
            guard let latest = try? tokenStore.readSession(serverID: serverID) else { return false }
            if let requestToken, latest.token != requestToken {
                // Late 401 from pre-rotation token must not log out rotated session.
                return false
            }
            return true
        }
    }

    private func mapHTTPError(status: Int, data: Data) -> APIError {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = obj["message"] as? String,
           !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return APIError(message: msg, statusCode: status, responseData: data)
        }
        switch status {
        case 401: return APIError(message: "登录已过期，请重新登录", statusCode: 401, responseData: data)
        case 404: return APIError(message: "请求的对象不存在", statusCode: 404, responseData: data)
        case 429: return APIError(message: "请求过于频繁，请稍后再试", statusCode: 429, responseData: data)
        default: return APIError(message: "请求失败 (HTTP \(status))", statusCode: status, responseData: data)
        }
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
