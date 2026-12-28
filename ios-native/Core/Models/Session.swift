import Foundation

public struct AuthSession: Codable, Equatable, Sendable {
    public let token: String
    public let expiresAt: Date
    public let expiresInSeconds: Int

    public init(token: String, expiresAt: Date, expiresInSeconds: Int) {
        self.token = token
        self.expiresAt = expiresAt
        self.expiresInSeconds = expiresInSeconds
    }

    public func needsRefresh(now: Date = Date()) -> Bool {
        let threshold: TimeInterval = 15 * 86400
        return expiresAt.timeIntervalSince(now) < threshold
    }

    public static func fromJSON(_ dict: [String: Any], now: Date = Date()) -> AuthSession {
        let ttl = (dict["expiresInSeconds"] as? NSNumber)?.intValue ?? 30 * 86400
        let expiresAt: Date
        if let raw = dict["expiresAt"] as? String,
           let parsed = DateParsing.parseISO8601(raw) {
            expiresAt = parsed
        } else {
            expiresAt = now.addingTimeInterval(TimeInterval(ttl))
        }
        return AuthSession(
            token: dict["token"] as? String ?? "",
            expiresAt: expiresAt,
            expiresInSeconds: ttl
        )
    }
}
