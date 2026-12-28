import Foundation

public enum WidgetLink {
    private static let allowedPathCharacters: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#[]@!$&'()*+,;=")
        return set
    }()

    public static func subscriptions(scheme: String, serverID: String? = nil) -> String {
        appendServerID(to: "\(scheme)://sub", serverID: serverID)
    }

    public static func subscriptionDetail(id: String, scheme: String, serverID: String? = nil) -> String {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowedPathCharacters) ?? id
        return appendServerID(to: "\(scheme)://sub/\(encoded)", serverID: serverID)
    }

    public static func dashboard(scheme: String, serverID: String? = nil) -> String {
        appendServerID(to: "\(scheme)://dashboard", serverID: serverID)
    }

    public static func logs(scheme: String, serverID: String? = nil) -> String {
        appendServerID(to: "\(scheme)://logs", serverID: serverID)
    }

    public static func settings(scheme: String, serverID: String? = nil) -> String {
        appendServerID(to: "\(scheme)://settings", serverID: serverID)
    }

    public static func localNotify(scheme: String, serverID: String? = nil) -> String {
        appendServerID(to: "\(scheme)://settings/local-notify", serverID: serverID)
    }

    private static func appendServerID(to base: String, serverID: String?) -> String {
        guard let serverID = serverID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !serverID.isEmpty,
              var components = URLComponents(string: base) else {
            return base
        }
        components.queryItems = [URLQueryItem(name: "serverId", value: serverID)]
        return components.string ?? base
    }
}
