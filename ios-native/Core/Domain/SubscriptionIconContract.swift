import Foundation

public enum SubscriptionIconContract {
    public static let version = 1
    public static let maxScalars = 16
    public static let maxUTF8Bytes = 64
    public static let fallbackSymbol = "card"
    public static let fallbackColor = "gray"

    public struct ColorSpec: Equatable, Sendable {
        public let id: String
        public let label: String
        public let legacyIndex: Int
        public let lightHex: String
        public let darkHex: String

        public init(id: String, label: String, legacyIndex: Int, lightHex: String, darkHex: String) {
            self.id = id
            self.label = label
            self.legacyIndex = legacyIndex
            self.lightHex = lightHex
            self.darkHex = darkHex
        }
    }

    public struct SymbolSpec: Equatable, Sendable {
        public let id: String
        public let label: String
        public let group: String
        public let sfSymbol: String

        public init(id: String, label: String, group: String, sfSymbol: String) {
            self.id = id
            self.label = label
            self.group = group
            self.sfSymbol = sfSymbol
        }
    }

    public struct RuleSpec: Equatable, Sendable {
        public let id: String
        public let color: String
        public let tokens: [String]

        public init(id: String, color: String, tokens: [String]) {
            self.id = id
            self.color = color
            self.tokens = tokens
        }
    }

    public static let groupLabels: [String: String] = [
        "media": "影音娱乐",
        "network": "网络与云",
        "work": "工作开发",
        "learning": "阅读学习",
        "communication": "通讯安全",
        "life": "生活出行"
    ]

    public static let groupOrder: [String] = [
        "media", "network", "work", "learning", "communication", "life"
    ]

    public static let colors: [ColorSpec] = [
        ColorSpec(id: "blue", label: "蓝", legacyIndex: 0, lightHex: "#1867CE", darkHex: "#296EB4"),
        ColorSpec(id: "indigo", label: "靛", legacyIndex: 1, lightHex: "#494BC2", darkHex: "#595AC4"),
        ColorSpec(id: "purple", label: "紫", legacyIndex: 2, lightHex: "#8339BB", darkHex: "#8942B9"),
        ColorSpec(id: "pink", label: "粉", legacyIndex: 3, lightHex: "#BF2676", darkHex: "#C13677"),
        ColorSpec(id: "red", label: "红", legacyIndex: 4, lightHex: "#C83335", darkHex: "#D33E43"),
        ColorSpec(id: "orange", label: "橙", legacyIndex: 5, lightHex: "#B55400", darkHex: "#BB5905"),
        ColorSpec(id: "green", label: "绿", legacyIndex: 6, lightHex: "#147D4A", darkHex: "#198557"),
        ColorSpec(id: "teal", label: "青", legacyIndex: 7, lightHex: "#007978", darkHex: "#0A8181"),
        ColorSpec(id: "gray", label: "灰", legacyIndex: 8, lightHex: "#616873", darkHex: "#686E77"),
        ColorSpec(id: "black", label: "黑", legacyIndex: 9, lightHex: "#1C1C1E", darkHex: "#37373C")
    ]

    public static let symbols: [SymbolSpec] = [
        // media
        SymbolSpec(id: "play", label: "播放", group: "media", sfSymbol: "play.fill"),
        SymbolSpec(id: "television", label: "电视", group: "media", sfSymbol: "tv.fill"),
        SymbolSpec(id: "film", label: "电影", group: "media", sfSymbol: "film.fill"),
        SymbolSpec(id: "headphones", label: "耳机", group: "media", sfSymbol: "headphones"),
        SymbolSpec(id: "music", label: "音乐", group: "media", sfSymbol: "music.note"),
        SymbolSpec(id: "game", label: "游戏", group: "media", sfSymbol: "gamecontroller.fill"),
        // network
        SymbolSpec(id: "cloud", label: "云存储", group: "network", sfSymbol: "icloud.fill"),
        SymbolSpec(id: "globe", label: "域名", group: "network", sfSymbol: "globe"),
        SymbolSpec(id: "server", label: "服务器", group: "network", sfSymbol: "server.rack"),
        SymbolSpec(id: "drive", label: "硬盘", group: "network", sfSymbol: "externaldrive.fill"),
        SymbolSpec(id: "wifi", label: "无线网络", group: "network", sfSymbol: "wifi"),
        SymbolSpec(id: "network", label: "网络", group: "network", sfSymbol: "network"),
        // work
        SymbolSpec(id: "work", label: "工作", group: "work", sfSymbol: "briefcase.fill"),
        SymbolSpec(id: "code", label: "开发", group: "work", sfSymbol: "chevron.left.forwardslash.chevron.right"),
        SymbolSpec(id: "sparkles", label: "人工智能", group: "work", sfSymbol: "sparkles"),
        SymbolSpec(id: "chip", label: "芯片", group: "work", sfSymbol: "cpu"),
        SymbolSpec(id: "terminal", label: "终端", group: "work", sfSymbol: "terminal.fill"),
        SymbolSpec(id: "grid", label: "工具", group: "work", sfSymbol: "square.grid.2x2.fill"),
        // learning
        SymbolSpec(id: "book", label: "阅读", group: "learning", sfSymbol: "book.fill"),
        SymbolSpec(id: "study", label: "学习", group: "learning", sfSymbol: "graduationcap.fill"),
        SymbolSpec(id: "news", label: "新闻", group: "learning", sfSymbol: "newspaper.fill"),
        SymbolSpec(id: "pencil", label: "笔记", group: "learning", sfSymbol: "pencil"),
        SymbolSpec(id: "palette", label: "设计", group: "learning", sfSymbol: "paintpalette.fill"),
        SymbolSpec(id: "camera", label: "相机", group: "learning", sfSymbol: "camera.fill"),
        // communication
        SymbolSpec(id: "chat", label: "社交", group: "communication", sfSymbol: "message.fill"),
        SymbolSpec(id: "send", label: "通讯", group: "communication", sfSymbol: "paperplane.fill"),
        SymbolSpec(id: "mail", label: "邮件", group: "communication", sfSymbol: "envelope.fill"),
        SymbolSpec(id: "phone", label: "电话", group: "communication", sfSymbol: "phone.fill"),
        SymbolSpec(id: "lock", label: "安全", group: "communication", sfSymbol: "lock.fill"),
        SymbolSpec(id: "key", label: "密钥", group: "communication", sfSymbol: "key.fill"),
        // life
        SymbolSpec(id: "card", label: "支付", group: "life", sfSymbol: "creditcard.fill"),
        SymbolSpec(id: "cart", label: "购物", group: "life", sfSymbol: "cart.fill"),
        SymbolSpec(id: "home", label: "家庭", group: "life", sfSymbol: "house.fill"),
        SymbolSpec(id: "car", label: "汽车", group: "life", sfSymbol: "car.fill"),
        SymbolSpec(id: "flight", label: "出行", group: "life", sfSymbol: "airplane"),
        SymbolSpec(id: "heart", label: "健康", group: "life", sfSymbol: "heart.fill")
    ]

    public static let rules: [RuleSpec] = [
        RuleSpec(id: "music", color: "green", tokens: ["spotify", "music", "音乐", "网易云"]),
        RuleSpec(id: "play", color: "red", tokens: ["netflix", "youtube", "emby", "plex", "disney+", "bilibili", "影音", "视频", "流媒体", "娱乐", "video"]),
        RuleSpec(id: "code", color: "black", tokens: ["github", "gitlab", "开发"]),
        RuleSpec(id: "sparkles", color: "indigo", tokens: ["chatgpt", "claude", "gemini", "人工智能", "ai"]),
        RuleSpec(id: "send", color: "blue", tokens: ["telegram", "电报"]),
        RuleSpec(id: "globe", color: "teal", tokens: ["vpn", "域名", "网络", "domain", "cloudflare"]),
        RuleSpec(id: "server", color: "blue", tokens: ["vps", "server", "服务器"]),
        RuleSpec(id: "cloud", color: "blue", tokens: ["云", "cloud", "存储", "drive", "dropbox"]),
        RuleSpec(id: "book", color: "orange", tokens: ["阅读", "学习", "教育", "book", "kindle"]),
        RuleSpec(id: "grid", color: "indigo", tokens: ["工具", "软件"]),
        RuleSpec(id: "chat", color: "green", tokens: ["社交", "通讯"]),
        RuleSpec(id: "phone", color: "teal", tokens: ["保号", "手机", "sim卡"])
    ]

    private static let colorByID: [String: ColorSpec] = Dictionary(uniqueKeysWithValues: colors.map { ($0.id, $0) })
    private static let colorByLegacyIndex: [Int: ColorSpec] = Dictionary(uniqueKeysWithValues: colors.map { ($0.legacyIndex, $0) })
    private static let symbolByID: [String: SymbolSpec] = Dictionary(uniqueKeysWithValues: symbols.map { ($0.id, $0) })
    private static let symbolIDBySF: [String: String] = Dictionary(uniqueKeysWithValues: symbols.map { ($0.sfSymbol, $0.id) })

    public static func colorSpec(id: String) -> ColorSpec {
        colorByID[id] ?? colorByID[fallbackColor]!
    }

    public static func colorSpec(legacyIndex: Int) -> ColorSpec? {
        colorByLegacyIndex[legacyIndex]
    }

    public static func symbolSpec(id: String) -> SymbolSpec {
        symbolByID[id] ?? symbolByID[fallbackSymbol]!
    }

    public static func symbolID(forSFSymbol sf: String) -> String? {
        symbolIDBySF[sf]
    }

    public static func isValidColorID(_ id: String?) -> Bool {
        guard let id else { return false }
        return colorByID[id] != nil
    }

    public static func isValidSymbolID(_ id: String?) -> Bool {
        guard let id else { return false }
        return symbolByID[id] != nil
    }

    public static func normalizeMatchText(_ input: String) -> String {
        input.precomposedStringWithCompatibilityMapping
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isForbiddenScalar(_ scalar: Unicode.Scalar) -> Bool {
        let cp = scalar.value
        if cp <= 0x001F || (cp >= 0x007F && cp <= 0x009F) { return true }
        if cp == 0x0020 || cp == 0x00A0 || cp == 0x1680
            || (cp >= 0x2000 && cp <= 0x200A)
            || cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F || cp == 0x3000 {
            return true
        }
        if cp == 0x003C || cp == 0x003E { return true }
        if cp == 0x061C || cp == 0x200B || cp == 0x200C || cp == 0x200E || cp == 0x200F
            || (cp >= 0x202A && cp <= 0x202E)
            || (cp >= 0x2060 && cp <= 0x206F)
            || cp == 0xFEFF {
            return true
        }
        return false
    }

    public static func validateCharacter(_ value: String) -> String? {
        if value.isEmpty { return "请输入 1 个字符或 Emoji" }
        if value != value.precomposedStringWithCanonicalMapping {
            return "字符必须为 NFC 规范化形式"
        }
        let scalars = Array(value.unicodeScalars)
        if scalars.count > maxScalars {
            return "字符过长（最多 \(maxScalars) 个 Unicode 标量）"
        }
        if value.utf8.count > maxUTF8Bytes {
            return "字符字节数超出限制"
        }
        if scalars.first?.value == 0x200D || scalars.last?.value == 0x200D {
            return "不支持孤立连接符"
        }
        if scalars.first?.value == 0xFE0F {
            return "不支持孤立变体选择符"
        }
        if scalars.contains(where: isForbiddenScalar) {
            return "包含不支持的空白、控制符或特殊字符"
        }
        if value.count != 1 {
            return "仅支持输入单个字符或单个 Emoji"
        }
        return nil
    }

    public static func validateJSONObject(_ raw: Any) -> Result<SubscriptionIconPreference, IconValidationError> {
        guard let dict = raw as? [String: Any] else {
            return .failure(IconValidationError("图标偏好格式无效"))
        }
        let allowedKeys: Set<String> = ["v", "mode", "value", "color"]
        guard Set(dict.keys) == allowedKeys else {
            return .failure(IconValidationError("包含未知或缺失的图标字段"))
        }
        guard let vNum = dict["v"] as? NSNumber,
              CFGetTypeID(vNum) != CFBooleanGetTypeID(),
              let vInt = dict["v"] as? Int,
              vInt == version else {
            return .failure(IconValidationError("不支持的图标契约版本"))
        }

        let validColor: String?
        if dict["color"] is NSNull {
            validColor = nil
        } else if let cStr = dict["color"] as? String, isValidColorID(cStr) {
            validColor = cStr
        } else {
            return .failure(IconValidationError("不支持的颜色 ID"))
        }

        guard let mode = dict["mode"] as? String else {
            return .failure(IconValidationError("不支持的图标模式"))
        }

        switch mode {
        case "auto":
            guard dict["value"] is NSNull else {
                return .failure(IconValidationError("自动模式下 value 必须为 null"))
            }
            return .success(.auto(color: validColor))
        case "symbol":
            guard let sVal = dict["value"] as? String, isValidSymbolID(sVal) else {
                return .failure(IconValidationError("未识别的符号 ID"))
            }
            return .success(.symbol(sVal, color: validColor))
        case "character":
            guard let cVal = dict["value"] as? String else {
                return .failure(IconValidationError("自定义字符必须为字符串"))
            }
            if let err = validateCharacter(cVal) {
                return .failure(IconValidationError(err))
            }
            return .success(.character(cVal, color: validColor))
        default:
            return .failure(IconValidationError("不支持的图标模式"))
        }
    }

    private static func isASCIIAlnum(_ unit: UInt8) -> Bool {
        (unit >= 0x30 && unit <= 0x39)
            || (unit >= 0x41 && unit <= 0x5A)
            || (unit >= 0x61 && unit <= 0x7A)
    }

    private static func tokenMatches(_ normalized: String, token: String) -> Bool {
        if token != "ai" {
            return normalized.contains(token)
        }
        let bytes = Array(normalized.utf8)
        guard bytes.count >= 2 else { return false }
        for i in 0...(bytes.count - 2) where bytes[i] == 0x61 && bytes[i + 1] == 0x69 {
            let leftOK = i == 0 || !isASCIIAlnum(bytes[i - 1])
            let rightOK = (i + 2) >= bytes.count || !isASCIIAlnum(bytes[i + 2])
            if leftOK && rightOK { return true }
        }
        return false
    }

    public static func resolve(fields: [String], choice: SubscriptionIconPreference? = nil) -> ResolvedSubscriptionIcon {
        let auto = resolveAuto(fields: fields)
        guard let choice else { return auto }
        let color = isValidColorID(choice.color) ? choice.color! : auto.color
        if choice.v > version {
            return ResolvedSubscriptionIcon(mode: "symbol", value: auto.value, color: color)
        }
        if choice.mode == "symbol", let val = choice.value, isValidSymbolID(val) {
            return ResolvedSubscriptionIcon(mode: "symbol", value: val, color: color)
        }
        if choice.mode == "character", let val = choice.value, validateCharacter(val) == nil {
            return ResolvedSubscriptionIcon(mode: "character", value: val, color: color)
        }
        return ResolvedSubscriptionIcon(mode: "symbol", value: auto.value, color: color)
    }

    private static func resolveAuto(fields: [String]) -> ResolvedSubscriptionIcon {
        for field in fields {
            let normalized = normalizeMatchText(field)
            if normalized.isEmpty { continue }
            for rule in rules {
                if rule.tokens.contains(where: { tokenMatches(normalized, token: $0) }) {
                    return ResolvedSubscriptionIcon(mode: "symbol", value: rule.id, color: rule.color)
                }
            }
        }
        return ResolvedSubscriptionIcon(mode: "symbol", value: fallbackSymbol, color: fallbackColor)
    }
}

public struct IconValidationError: Error, Equatable, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct SubscriptionIconPreference: Codable, Equatable, Sendable {
    public let v: Int
    public let mode: String
    public let value: String?
    public let color: String?

    public init(v: Int = SubscriptionIconContract.version, mode: String, value: String? = nil, color: String? = nil) {
        self.v = v
        self.mode = mode
        self.value = value
        self.color = color
    }

    public static func auto(color: String? = nil) -> SubscriptionIconPreference {
        SubscriptionIconPreference(mode: "auto", value: nil, color: color)
    }

    public static func symbol(_ id: String, color: String? = nil) -> SubscriptionIconPreference {
        SubscriptionIconPreference(mode: "symbol", value: id, color: color)
    }

    public static func character(_ char: String, color: String? = nil) -> SubscriptionIconPreference {
        SubscriptionIconPreference(mode: "character", value: char, color: color)
    }

    public var isAutoDefault: Bool {
        mode == "auto" && value == nil && color == nil
    }

    public var sourceLabel: String {
        if mode == "character" { return "自定义字符" }
        if mode == "symbol" { return "手动图标" }
        if color != nil { return "仅改颜色" }
        return "自动匹配"
    }

    enum CodingKeys: String, CodingKey {
        case v, mode, value, color
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(v, forKey: .v)
        try c.encode(mode, forKey: .mode)
        if let value {
            try c.encode(value, forKey: .value)
        } else {
            try c.encodeNil(forKey: .value)
        }
        if let color {
            try c.encode(color, forKey: .color)
        } else {
            try c.encodeNil(forKey: .color)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawV = try c.decodeIfPresent(Int.self, forKey: .v) ?? SubscriptionIconContract.version
        let rawMode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "auto"
        let rawValue = try c.decodeIfPresent(String.self, forKey: .value)
        let rawColor = try c.decodeIfPresent(String.self, forKey: .color)
        let safeColor = SubscriptionIconContract.isValidColorID(rawColor) ? rawColor : nil
        if rawV > SubscriptionIconContract.version {
            self = SubscriptionIconPreference(v: rawV, mode: "auto", value: nil, color: safeColor)
        } else if rawMode == "symbol", let rawValue, SubscriptionIconContract.isValidSymbolID(rawValue) {
            self = .symbol(rawValue, color: safeColor)
        } else if rawMode == "character", let rawValue, SubscriptionIconContract.validateCharacter(rawValue) == nil {
            self = .character(rawValue, color: safeColor)
        } else {
            self = .auto(color: safeColor)
        }
    }

    public func toJSONObject() -> [String: Any] {
        [
            "v": v,
            "mode": mode,
            "value": value ?? NSNull(),
            "color": color ?? NSNull()
        ]
    }
}

public struct SubscriptionIconState: Codable, Equatable, Sendable {
    public let revision: Int
    public let icon: SubscriptionIconPreference
    public let updatedAt: String?
    public let updatedBy: String?

    public init(revision: Int, icon: SubscriptionIconPreference, updatedAt: String? = nil, updatedBy: String? = nil) {
        self.revision = revision
        self.icon = icon
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
    }
}

public struct ResolvedSubscriptionIcon: Equatable, Sendable {
    public let mode: String
    public let value: String
    public let color: String

    public init(mode: String, value: String, color: String) {
        self.mode = mode
        self.value = value
        self.color = color
    }
}

public struct LegacySubscriptionIconRecord: Codable, Equatable, Sendable {
    public var symbol: String?
    public var color: Int?
    public var character: String?

    public init(symbol: String? = nil, color: Int? = nil, character: String? = nil) {
        self.symbol = symbol
        self.color = color
        self.character = character
    }
}

public struct LegacyMigrationResult: Equatable, Sendable {
    public let preference: SubscriptionIconPreference
    public let unmappedSFSymbol: String?

    public init(preference: SubscriptionIconPreference, unmappedSFSymbol: String? = nil) {
        self.preference = preference
        self.unmappedSFSymbol = unmappedSFSymbol
    }
}

public enum LegacySubscriptionIconMigrator {
    public static func legacyKey(serverID: String, subscriptionID: String) -> String {
        "subscription.icon.v1.\(serverID.utf8.count):\(serverID):\(subscriptionID)"
    }

    /// 转换旧版 `UserDefaults` 图标记录（绝不在此函数内写入或删除存储）。
    /// - 保留 color index 0 作为 `"blue"`（非 falsy）。
    /// - character 优先于 symbol。
    /// - 若远端已有 `revision > 0`，绝不覆盖/复活旧值。
    public static func convert(
        _ legacy: LegacySubscriptionIconRecord,
        remoteState: SubscriptionIconState? = nil
    ) -> LegacyMigrationResult? {
        if let remoteState, remoteState.revision > 0 {
            return nil
        }

        let mappedColor: String?
        if let idx = legacy.color, let spec = SubscriptionIconContract.colorSpec(legacyIndex: idx) {
            mappedColor = spec.id
        } else {
            mappedColor = nil
        }

        if let rawChar = legacy.character?.precomposedStringWithCanonicalMapping,
           !rawChar.isEmpty,
           SubscriptionIconContract.validateCharacter(rawChar) == nil {
            return LegacyMigrationResult(
                preference: .character(rawChar, color: mappedColor),
                unmappedSFSymbol: nil
            )
        }

        if let sf = legacy.symbol, !sf.isEmpty {
            if let mappedID = SubscriptionIconContract.symbolID(forSFSymbol: sf) {
                return LegacyMigrationResult(
                    preference: .symbol(mappedID, color: mappedColor),
                    unmappedSFSymbol: nil
                )
            }
            return LegacyMigrationResult(
                preference: .auto(color: mappedColor),
                unmappedSFSymbol: sf
            )
        }

        if let mappedColor {
            return LegacyMigrationResult(
                preference: .auto(color: mappedColor),
                unmappedSFSymbol: nil
            )
        }

        return nil
    }
}
