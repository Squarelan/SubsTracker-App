import Foundation

public enum AppThemeMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public enum AppPalette: String, CaseIterable, Codable, Identifiable, Sendable {
    case ocean
    case indigo
    case emerald
    case amber
    case rose

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ocean: return "海蓝"
        case .indigo: return "靛蓝"
        case .emerald: return "松绿"
        case .amber: return "琥珀"
        case .rose: return "绯红"
        }
    }

    public var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .ocean: return (0.04, 0.52, 1.00)
        case .indigo: return (0.35, 0.34, 0.84)
        case .emerald: return (0.12, 0.67, 0.44)
        case .amber: return (0.91, 0.56, 0.10)
        case .rose: return (0.90, 0.27, 0.42)
        }
    }
}

public struct TabCustomization: Codable, Equatable, Identifiable, Sendable {
    public static let lockedTabIDs: Set<String> = ["subscriptions", "settings"]

    public let id: String
    public var title: String
    public var isVisible: Bool

    public var isLockedVisible: Bool {
        Self.lockedTabIDs.contains(id)
    }

    public init(id: String, title: String, isVisible: Bool) {
        self.id = id
        self.title = title
        self.isVisible = Self.lockedTabIDs.contains(id) ? true : isVisible
    }
}

public struct NavigationPreset: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let themeMode: AppThemeMode
    public let palette: AppPalette
    public let tabs: [TabCustomization]
}

public struct NavigationPreferences: Codable, Equatable, Sendable {
    public var themeMode: AppThemeMode
    public var palette: AppPalette
    public var tabs: [TabCustomization]
    public var presets: [NavigationPreset]

    public init(
        themeMode: AppThemeMode = .system,
        palette: AppPalette = .ocean,
        tabs: [TabCustomization] = NavigationPreferences.defaultTabs,
        presets: [NavigationPreset] = []
    ) {
        self.themeMode = themeMode
        self.palette = palette
        self.tabs = NavigationPreferences.sanitizedTabs(tabs)
        self.presets = presets
    }

    public static let defaultTabs: [TabCustomization] = [
        TabCustomization(id: "subscriptions", title: "订阅", isVisible: true),
        TabCustomization(id: "dashboard", title: "仪表盘", isVisible: true),
        TabCustomization(id: "logs", title: "日志", isVisible: true),
        TabCustomization(id: "settings", title: "设置", isVisible: true)
    ]

    public static let `default` = NavigationPreferences()

    public static func validateTabTitle(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "标签名称不能为空" }
        guard trimmed.count <= 4 else { return "标签名称最多 4 个字符" }
        return nil
    }

    public static func sanitizedTabs(_ input: [TabCustomization]) -> [TabCustomization] {
        let defaultsByID = Dictionary(uniqueKeysWithValues: defaultTabs.map { ($0.id, $0) })
        var seen = Set<String>()
        var result: [TabCustomization] = []
        for item in input {
            guard let fallback = defaultsByID[item.id], !seen.contains(item.id) else { continue }
            seen.insert(item.id)
            let cleanedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = (1...4).contains(cleanedTitle.count) ? cleanedTitle : fallback.title
            let finalVisible = TabCustomization.lockedTabIDs.contains(item.id) ? true : item.isVisible
            result.append(TabCustomization(id: item.id, title: finalTitle, isVisible: finalVisible))
        }
        for fallback in defaultTabs where !seen.contains(fallback.id) {
            result.append(fallback)
        }
        return result
    }

    public func isVisible(tabID: String) -> Bool {
        if TabCustomization.lockedTabIDs.contains(tabID) { return true }
        return tabs.first(where: { $0.id == tabID })?.isVisible ?? true
    }

    public func displayTitle(for tabID: String, fallback: String) -> String {
        tabs.first(where: { $0.id == tabID })?.title ?? fallback
    }

    public var visibleTabs: [TabCustomization] {
        tabs.filter { $0.isVisible || $0.isLockedVisible }
    }

    public var hiddenTabIDs: [String] {
        tabs.filter { !$0.isVisible && !$0.isLockedVisible }.map(\.id)
    }

    public mutating func applyPreset(_ preset: NavigationPreset) {
        themeMode = preset.themeMode
        palette = preset.palette
        tabs = Self.sanitizedTabs(preset.tabs)
    }

    public mutating func saveCurrentAsPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = NavigationPreset(
            id: UUID().uuidString.lowercased(),
            name: String(trimmed.prefix(16)),
            themeMode: themeMode,
            palette: palette,
            tabs: tabs
        )
        presets.insert(preset, at: 0)
        if presets.count > 8 {
            presets = Array(presets.prefix(8))
        }
    }

    public static func load(defaults: UserDefaults = .standard, key: String = "subs_native_nav_prefs_v1") -> NavigationPreferences {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(NavigationPreferences.self, from: data) else {
            return .default
        }
        return NavigationPreferences(
            themeMode: decoded.themeMode,
            palette: decoded.palette,
            tabs: sanitizedTabs(decoded.tabs),
            presets: decoded.presets
        )
    }

    public func save(defaults: UserDefaults = .standard, key: String = "subs_native_nav_prefs_v1") {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: key)
        }
    }
}
