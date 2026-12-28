import Foundation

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
        return SafeConfig()
    }

    public func saveConfig(_ patch: [String: Any]) async throws -> SafeConfig {
        let body = try JSONSerialization.data(withJSONObject: patch)
        let (data, _) = try await client.sendData(method: "POST", path: "/api/config", body: body)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ok = obj["success"] as? Bool, !ok {
                throw APIError(message: (obj["message"] as? String) ?? "保存配置失败")
            }
            if let inner = obj["config"] as? [String: Any] {
                return SafeConfig(dictionary: inner)
            }
            return SafeConfig(dictionary: obj)
        }
        return SafeConfig(dictionary: patch)
    }

    public func saveReminderRuleTemplates(_ templates: [ReminderRuleTemplate]) async throws -> SafeConfig {
        let encoded = try JSONEncoder().encode(templates)
        let jsonArray = (try? JSONSerialization.jsonObject(with: encoded)) ?? []
        return try await saveConfig(["REMINDER_RULE_TEMPLATES": jsonArray])
    }
}
