import Foundation

public enum Endpoint {
    private static let pathSegmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#[]@!$&'()*+,;=")
        return set
    }()

    public static func encodeSegment(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? raw
    }

    /// Preserves any path prefix on `baseURL` and appends `path` + query items safely.
    public static func buildURL(
        baseURL: String,
        path: String,
        queryItems: [URLQueryItem] = []
    ) throws -> URL {
        let normalized = ServerProfile.normalizeBaseUrl(baseURL)
        guard var components = URLComponents(string: normalized),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            throw APIError(message: "请输入合法的服务器地址（如 https://sub.example.com）")
        }

        let basePath = components.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        if basePath.isEmpty {
            components.percentEncodedPath = cleanPath
        } else {
            components.percentEncodedPath = "/\(basePath)\(cleanPath)"
        }

        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw APIError(message: "无法构造有效的请求地址")
        }
        return url
    }

    public static func sameOrigin(_ url: URL, baseURL: String) -> Bool {
        guard let base = URL(string: ServerProfile.normalizeBaseUrl(baseURL)) else { return false }
        return url.scheme?.lowercased() == base.scheme?.lowercased() &&
            url.host?.lowercased() == base.host?.lowercased() &&
            url.port == base.port
    }
}
