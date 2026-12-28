import Foundation

public enum DeepLinkTarget: Equatable, Sendable {
    case subscriptions
    case subscriptionDetail(id: String)
    case dashboard
    case logs
    case settings
    case localNotifySettings
}

public struct ParsedDeepLink: Equatable, Sendable {
    public let target: DeepLinkTarget
    public let serverID: String?

    public init(target: DeepLinkTarget, serverID: String? = nil) {
        self.target = target
        self.serverID = serverID
    }
}

public enum DeepLinkParser {
    public static func parse(_ url: URL, acceptedSchemes: Set<String>) -> ParsedDeepLink? {
        guard let scheme = url.scheme?.lowercased(),
              acceptedSchemes.contains(scheme) else {
            return nil
        }

        let host = url.host?.lowercased() ?? ""
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // Decode percent-encoded path segment ONCE so `%2F` stays inside a single ID.
        let rawSegments = (components?.percentEncodedPath ?? "")
            .split(separator: "/")
            .map { String($0) }
            .filter { !$0.isEmpty }
        let decodedFirst = rawSegments.first.flatMap { $0.removingPercentEncoding } ?? rawSegments.first

        let serverIDRaw = components?.queryItems?.first(where: { $0.name == "serverId" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let serverID = (serverIDRaw?.isEmpty == false) ? serverIDRaw : nil

        let target: DeepLinkTarget
        switch host {
        case "sub":
            if let id = decodedFirst, !id.isEmpty {
                target = .subscriptionDetail(id: id)
            } else {
                target = .subscriptions
            }
        case "dashboard":
            target = .dashboard
        case "logs":
            target = .logs
        case "settings":
            if decodedFirst == "local-notify" {
                target = .localNotifySettings
            } else {
                target = .settings
            }
        default:
            target = .subscriptions
        }
        return ParsedDeepLink(target: target, serverID: serverID)
    }
}

public struct PendingIntent: Equatable, Sendable {
    public let id: UUID
    public let deepLink: ParsedDeepLink
    public let receivedAt: Date

    public init(id: UUID = UUID(), deepLink: ParsedDeepLink, receivedAt: Date = Date()) {
        self.id = id
        self.deepLink = deepLink
        self.receivedAt = receivedAt
    }
}

@MainActor
public final class PendingIntentQueue: ObservableObject {
    @Published public private(set) var pending: PendingIntent?
    private var lastConsumedFingerprint: String?

    public init() {}

    public func enqueue(_ deepLink: ParsedDeepLink, now: Date = Date()) {
        let fp = "\(deepLink.target)-\(deepLink.serverID ?? "")"
        if pending.map({ "\($0.deepLink.target)-\($0.deepLink.serverID ?? "")" }) == fp {
            return
        }
        pending = PendingIntent(deepLink: deepLink, receivedAt: now)
    }

    public func consumeIfReady(isAuthenticated: Bool, isLocked: Bool) -> ParsedDeepLink? {
        guard isAuthenticated, !isLocked, let current = pending else { return nil }
        pending = nil
        lastConsumedFingerprint = "\(current.deepLink.target)-\(current.deepLink.serverID ?? "")"
        return current.deepLink
    }

    public func clear() {
        pending = nil
        lastConsumedFingerprint = nil
    }

    public var lastFingerprint: String? { lastConsumedFingerprint }
}
