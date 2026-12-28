import Foundation

public struct AppIdentity: Sendable, Equatable {
    public static let productionBundleID = "dev.sqdevs.substracker"
    public static let productionWidgetBundleID = "dev.sqdevs.substracker.widget"
    public static let productionAppGroupID = "group.dev.sqdevs.substracker"
    public static let productionURLScheme = "substracker"
    public static let productionBGTaskIdentifier = "dev.sqdevs.substracker.refresh"

    public let bundleIdentifier: String
    public let appGroupID: String
    public let urlScheme: String
    public let bgTaskIdentifier: String
    public let marketingVersion: String
    public let buildNumber: String

    public init(
        bundleIdentifier: String,
        appGroupID: String,
        urlScheme: String,
        bgTaskIdentifier: String,
        marketingVersion: String,
        buildNumber: String
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appGroupID = appGroupID
        self.urlScheme = urlScheme
        self.bgTaskIdentifier = bgTaskIdentifier
        self.marketingVersion = marketingVersion
        self.buildNumber = buildNumber
    }

    public var isPreviewOrDevelopment: Bool {
        bundleIdentifier != Self.productionBundleID
    }

    public var usesProductionIdentifiers: Bool {
        bundleIdentifier == Self.productionBundleID ||
            appGroupID == Self.productionAppGroupID ||
            urlScheme == Self.productionURLScheme ||
            bgTaskIdentifier == Self.productionBGTaskIdentifier
    }

    public static func from(bundle: Bundle = .main) -> AppIdentity {
        let info = bundle.infoDictionary ?? [:]
        let bundleID = bundle.bundleIdentifier ?? (info["CFBundleIdentifier"] as? String ?? "dev.sqdevs.substracker.native.preview")
        let appGroup = info["SubsTrackerAppGroup"] as? String ?? "group.\(bundleID)"
        let urlScheme = info["SubsTrackerURLScheme"] as? String ?? "substracker-preview"
        let bgTask = info["SubsTrackerBGTaskIdentifier"] as? String ?? "\(bundleID).refresh"
        let version = info["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let build = info["CFBundleVersion"] as? String ?? "2002"
        return AppIdentity(
            bundleIdentifier: bundleID,
            appGroupID: appGroup,
            urlScheme: urlScheme,
            bgTaskIdentifier: bgTask,
            marketingVersion: version,
            buildNumber: build
        )
    }

    public static var current: AppIdentity {
        from(bundle: .main)
    }
}
