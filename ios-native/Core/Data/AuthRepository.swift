import Foundation

public struct AuthRepository: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func login(baseURL: String, username: String, password: String) async throws -> AuthSession {
        let normalized = ServerProfile.normalizeBaseUrl(baseURL)
        let url = try Endpoint.buildURL(baseURL: normalized, path: "/api/login")
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("bearer", forHTTPHeaderField: "X-Auth-Mode")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "returnToken": true
        ])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let err as URLError {
            let isTLS = err.code == .serverCertificateUntrusted ||
                err.code == .serverCertificateHasBadDate ||
                err.code == .serverCertificateNotYetValid ||
                err.code == .serverCertificateHasUnknownRoot ||
                err.code == .secureConnectionFailed
            if isTLS {
                throw APIError(message: "TLS 证书校验失败，已拒绝连接（不支持跳过校验）", isNetworkError: true, isTLSError: true)
            }
            throw APIError(message: "连接服务器失败，请检查地址与网络", isNetworkError: true)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "服务端返回了无效响应")
        }
        guard let map = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw APIError(message: "服务端返回了非 JSON 响应，请检查地址", statusCode: http.statusCode)
        }
        guard (200...299).contains(http.statusCode), map["success"] as? Bool == true else {
            let fallback = http.statusCode == 429 ? "登录尝试过多，请 5 分钟后再试" : "用户名或密码错误"
            throw APIError(message: map["message"] as? String ?? fallback, statusCode: http.statusCode)
        }
        guard let token = map["token"] as? String, !token.isEmpty else {
            throw APIError(message: "服务端未返回 Bearer Token，请先升级 SubsTracker 后端")
        }
        return AuthSession.fromJSON(map)
    }

    public func logout(client: APIClient, preLogoutToken: String?) async {
        client.invalidate()
        var headers: [String: String] = [:]
        if let preLogoutToken, !preLogoutToken.isEmpty {
            headers["Authorization"] = "Bearer \(preLogoutToken)"
        }
        _ = try? await client.sendData(
            method: "POST",
            path: "/api/logout",
            headers: headers,
            skipRefresh: true,
            timeout: 5
        )
    }

    public func checkVersion(client: APIClient) async -> String? {
        guard let (data, _) = try? await client.sendData(method: "GET", path: "/api/version"),
              let map = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return map["version"] as? String
    }
}
