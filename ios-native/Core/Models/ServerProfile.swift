import Foundation

public struct ServerProfile: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var baseUrl: String
    public var username: String
    public var lastSyncedAt: Date?

    public init(
        id: String,
        name: String,
        baseUrl: String,
        username: String,
        lastSyncedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.baseUrl = Self.normalizeBaseUrl(baseUrl)
        self.username = username
        self.lastSyncedAt = lastSyncedAt
    }

    public static func normalizeBaseUrl(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    public var hostDisplay: String {
        URL(string: baseUrl)?.host ?? baseUrl
    }

    public var isValidServerURL: Bool {
        guard let uri = URL(string: Self.normalizeBaseUrl(baseUrl)),
              let scheme = uri.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = uri.host,
              !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return true
    }

    public func isValidScheme(allowInsecureHTTP: Bool = true) -> Bool {
        guard let uri = URL(string: Self.normalizeBaseUrl(baseUrl)),
              let scheme = uri.scheme?.lowercased(),
              let host = uri.host, !host.isEmpty else { return false }
        return allowInsecureHTTP ? (scheme == "http" || scheme == "https") : scheme == "https"
    }
}
