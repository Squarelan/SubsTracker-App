import Foundation

public struct ConfigUpdateResult: Sendable, Equatable {
    public let success: Bool
    public let config: SafeConfig
    public let rotatedSession: AuthSession?

    public init(success: Bool, config: SafeConfig, rotatedSession: AuthSession? = nil) {
        self.success = success
        self.config = config
        self.rotatedSession = rotatedSession
    }
}

public struct RestoreResult: Sendable, Equatable {
    public let message: String
    public let subscriptions: Int
    public let reminderRules: Int
    public let categories: Int
    public let configRestored: Bool
    public let secretsApplied: Bool
    public let failedItems: [String]

    public init(
        message: String,
        subscriptions: Int = 0,
        reminderRules: Int = 0,
        categories: Int = 0,
        configRestored: Bool = false,
        secretsApplied: Bool = false,
        failedItems: [String] = []
    ) {
        self.message = message
        self.subscriptions = subscriptions
        self.reminderRules = reminderRules
        self.categories = categories
        self.configRestored = configRestored
        self.secretsApplied = secretsApplied
        self.failedItems = failedItems
    }

    public static func fromJSON(_ map: [String: Any]) -> RestoreResult {
        let stats = (map["stats"] as? [String: Any]) ?? [:]
        let failed = (map["failedItems"] as? [Any])?.map { "\($0)" }
            ?? (stats["failedItems"] as? [Any])?.map { "\($0)" }
            ?? []
        return RestoreResult(
            message: (map["message"] as? String) ?? "恢复完成",
            subscriptions: (stats["subscriptions"] as? NSNumber)?.intValue ?? 0,
            reminderRules: (stats["reminderRules"] as? NSNumber)?.intValue ?? 0,
            categories: (stats["categories"] as? NSNumber)?.intValue ?? 0,
            configRestored: (stats["configRestored"] as? Bool) ?? false,
            secretsApplied: (stats["secretsApplied"] as? Bool) ?? false,
            failedItems: failed
        )
    }
}

public struct ConfigRepository: Sendable {
    public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getConfig() async throws -> SafeConfig {
        let (data, _) = try await client.sendData(method: "GET", path: "/api/config")
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ok = obj["success"] as? Bool, !ok {
                throw APIError(message: (obj["message"] as? String) ?? "读取配置失败")
            }
            if let inner = obj["config"] as? [String: Any] {
                return SafeConfig(dictionary: inner)
            }
            return SafeConfig(dictionary: obj)
        }
        throw APIError(message: "配置数据格式异常")
    }

    public func updateConfig(_ patch: [String: Any]) async throws -> ConfigUpdateResult {
        let body = try JSONSerialization.data(withJSONObject: patch)
        let (data, _) = try await client.sendData(method: "POST", path: "/api/config", body: body)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError(message: "保存配置响应格式异常")
        }
        if let ok = obj["success"] as? Bool, !ok {
            throw APIError(message: (obj["message"] as? String) ?? "保存配置失败")
        }
        var rotated: AuthSession?
        if let newToken = obj["token"] as? String, !newToken.isEmpty {
            let session = AuthSession.fromJSON(obj)
            try client.commitRotatedSession(session)
            rotated = session
        }
        let nextConfig: SafeConfig
        if let inner = obj["config"] as? [String: Any] {
            nextConfig = SafeConfig(dictionary: inner)
        } else {
            nextConfig = SafeConfig(dictionary: patch)
        }
        return ConfigUpdateResult(success: true, config: nextConfig, rotatedSession: rotated)
    }

    public func saveConfig(_ patch: [String: Any]) async throws -> SafeConfig {
        let result = try await updateConfig(patch)
        return result.config
    }

    public func saveReminderRuleTemplates(_ templates: [ReminderRuleTemplate]) async throws -> SafeConfig {
        let encoded = try JSONEncoder().encode(templates)
        let jsonArray = (try? JSONSerialization.jsonObject(with: encoded)) ?? []
        return try await saveConfig(["REMINDER_RULE_TEMPLATES": jsonArray])
    }

    public func testChannel(type: String, overrides: [String: Any] = [:]) async throws -> String {
        var payload = overrides
        payload["type"] = type
        payload.removeValue(forKey: "CLEAR_SECRET_FIELDS")
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await client.sendData(method: "POST", path: "/api/test-notification", body: body)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ok = obj["success"] as? Bool, !ok {
                throw APIError(message: (obj["message"] as? String) ?? "测试发送失败")
            }
            return (obj["message"] as? String) ?? "测试通知发送成功"
        }
        return "测试通知发送成功"
    }

    public func exportBackup(includeSecrets: Bool = false) async throws -> String {
        let (data, _) = try await client.sendData(
            method: "GET",
            path: "/api/backup",
            queryItems: [URLQueryItem(name: "includeSecrets", value: includeSecrets ? "1" : "0")]
        )
        if let obj = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: pretty, encoding: .utf8) {
            return str
        }
        guard let str = String(data: data, encoding: .utf8) else {
            throw APIError(message: "导出备份编码异常")
        }
        return str
    }

    public func importBackup(
        backupJSONData: Data,
        mode: String,
        includeSecrets: Bool = false
    ) async throws -> RestoreResult {
        guard let backupObj = try? JSONSerialization.jsonObject(with: backupJSONData) as? [String: Any] else {
            throw APIError(message: "备份 JSON 格式无效")
        }
        let body = try JSONSerialization.data(withJSONObject: [
            "backup": backupObj,
            "mode": mode,
            "includeSecrets": includeSecrets
        ])
        let (data, _) = try await client.sendData(method: "POST", path: "/api/restore", body: body)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError(message: "恢复备份响应格式异常")
        }
        if let ok = obj["success"] as? Bool, !ok {
            throw APIError(message: (obj["message"] as? String) ?? "恢复失败")
        }
        return RestoreResult.fromJSON(obj)
    }

    public func getServerVersion() async throws -> String? {
        let (data, _) = try await client.sendData(method: "GET", path: "/api/version")
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (obj["version"] as? String) ?? (obj["data"] as? [String: Any])?["version"] as? String
    }
}
