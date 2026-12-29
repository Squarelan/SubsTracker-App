import Foundation

public struct AppVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let preRelease: String

    public var isPreRelease: Bool { !preRelease.isEmpty }

    public var description: String {
        isPreRelease ? "\(major).\(minor).\(patch)-\(preRelease)" : "\(major).\(minor).\(patch)"
    }

    public init(major: Int, minor: Int, patch: Int, preRelease: String = "") {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.preRelease = preRelease
    }

    public static func parse(_ raw: String) -> AppVersion {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        let withoutBuild = cleaned.split(separator: "+", maxSplits: 1).first.map(String.init) ?? cleaned
        let dashParts = withoutBuild.split(separator: "-", maxSplits: 1)
        let corePart = dashParts.first.map(String.init) ?? ""
        let prePart = dashParts.count > 1 ? String(dashParts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let segments = corePart.split(separator: ".").map { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 }
        return AppVersion(
            major: segments.count > 0 ? segments[0] : 0,
            minor: segments.count > 1 ? segments[1] : 0,
            patch: segments.count > 2 ? segments[2] : 0,
            preRelease: prePart
        )
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        if !lhs.isPreRelease && !rhs.isPreRelease { return false }
        if !lhs.isPreRelease && rhs.isPreRelease { return false }
        if lhs.isPreRelease && !rhs.isPreRelease { return true }

        let aParts = lhs.preRelease.split(separator: ".").map(String.init)
        let bParts = rhs.preRelease.split(separator: ".").map(String.init)
        let maxLen = max(aParts.count, bParts.count)
        for i in 0..<maxLen {
            if i >= aParts.count { return true }
            if i >= bParts.count { return false }
            if let aNum = Int(aParts[i]), let bNum = Int(bParts[i]) {
                if aNum != bNum { return aNum < bNum }
            } else if aParts[i] != bParts[i] {
                return aParts[i] < bParts[i]
            }
        }
        return false
    }
}

public struct ReleaseAsset: Equatable, Identifiable, Sendable {
    public let name: String
    public let downloadURL: String
    public let sizeBytes: Int

    public var id: String { name }

    public var formattedSize: String {
        if sizeBytes <= 0 { return "" }
        if sizeBytes < 1024 * 1024 {
            return "\(sizeBytes / 1024) KB"
        }
        return String(format: "%.1f MB", Double(sizeBytes) / (1024.0 * 1024.0))
    }

    public init(name: String, downloadURL: String, sizeBytes: Int) {
        self.name = name
        self.downloadURL = downloadURL
        self.sizeBytes = sizeBytes
    }
}

public struct AppUpdateInfo: Equatable, Sendable {
    public let currentVersion: String
    public let latestVersion: String
    public let hasUpdate: Bool
    public let releaseTitle: String
    public let releaseNotes: String
    public let releaseURL: String
    public let publishedAt: Date?
    public let assets: [ReleaseAsset]

    /// Picks iOS `.ipa` artifacts ONLY (`unsigned.ipa` first, then `.ipa`).
    /// Never returns `.apk` or any Android artifact.
    public var recommendedIOSAsset: ReleaseAsset? {
        for asset in assets {
            if asset.name.lowercased().contains("unsigned.ipa") {
                return asset
            }
        }
        for asset in assets {
            if asset.name.lowercased().hasSuffix(".ipa") {
                return asset
            }
        }
        return nil
    }

    public var checksumAsset: ReleaseAsset? {
        assets.first(where: { $0.name.lowercased() == "sha256sums.txt" })
    }

    public static func fromGitHubReleaseJSON(_ obj: [String: Any], currentVersion: String) -> AppUpdateInfo {
        let tagName = (obj["tag_name"] as? String) ?? ""
        let parsedCurrent = AppVersion.parse(currentVersion)
        let parsedLatest = AppVersion.parse(tagName)
        let rawAssets = (obj["assets"] as? [[String: Any]]) ?? []
        let assets = rawAssets.compactMap { item -> ReleaseAsset? in
            let name = (item["name"] as? String) ?? ""
            let url = (item["browser_download_url"] as? String) ?? ""
            let size = (item["size"] as? NSNumber)?.intValue ?? 0
            guard !name.isEmpty, !url.isEmpty else { return nil }
            return ReleaseAsset(name: name, downloadURL: url, sizeBytes: size)
        }
        let rawName = ((obj["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pubRaw = obj["published_at"] as? String
        return AppUpdateInfo(
            currentVersion: parsedCurrent.description,
            latestVersion: parsedLatest.description,
            hasUpdate: parsedLatest > parsedCurrent,
            releaseTitle: rawName.isEmpty ? tagName : rawName,
            releaseNotes: ((obj["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            releaseURL: (obj["html_url"] as? String) ?? AppUpdateChecker.releasesPageURLString,
            publishedAt: pubRaw.flatMap { DateParsing.parseISO8601($0) },
            assets: assets
        )
    }
}

public enum AppUpdateChecker {
    public static let defaultEndpointURL = URL(string: "https://api.github.com/repos/Squarelan/SubsTracker-App/releases/latest")!
    public static let releasesPageURLString = "https://github.com/Squarelan/SubsTracker-App/releases"

    public static func fetchLatest(
        endpointURL: URL = defaultEndpointURL,
        currentVersion: String,
        session: URLSession = .shared
    ) async throws -> AppUpdateInfo {
        var req = URLRequest(url: endpointURL, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError(message: "检查更新失败 (HTTP \(code))，请稍后重试", statusCode: code)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError(message: "更新信息格式异常，请稍后重试")
        }
        return AppUpdateInfo.fromGitHubReleaseJSON(obj, currentVersion: currentVersion)
    }
}
