import Foundation

public struct SubscriptionRepository: Sendable {
    public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func list() async throws -> [Subscription] {
        let (data, _) = try await client.sendData(method: "GET", path: "/api/subscriptions")
        return try JSONDecoder().decode([Subscription].self, from: data)
    }

    public func getByID(_ id: String) async throws -> Subscription {
        let encoded = Endpoint.encodeSegment(id)
        let (data, _) = try await client.sendData(method: "GET", path: "/api/subscriptions/\(encoded)")
        return try JSONDecoder().decode(Subscription.self, from: data)
    }

    public func create(_ payload: SubscriptionWritePayload) async throws -> Subscription {
        let body = try JSONEncoder().encode(payload)
        let (data, _) = try await client.sendData(method: "POST", path: "/api/subscriptions", body: body)
        return try decodeSubscriptionEnvelope(data, fallbackMessage: "创建失败")
    }

    public func update(id: String, payload: SubscriptionWritePayload) async throws -> Subscription {
        let encoded = Endpoint.encodeSegment(id)
        let body = try JSONEncoder().encode(payload)
        let (data, _) = try await client.sendData(method: "PUT", path: "/api/subscriptions/\(encoded)", body: body)
        return try decodeSubscriptionEnvelope(data, fallbackMessage: "更新失败")
    }

    public func delete(id: String) async throws {
        let encoded = Endpoint.encodeSegment(id)
        let (data, _) = try await client.sendData(method: "DELETE", path: "/api/subscriptions/\(encoded)")
        try checkOptionalSuccess(data, fallbackMessage: "删除失败")
    }

    public func renew(
        id: String,
        paymentDate: String? = nil,
        amount: Double? = nil,
        periodMultiplier: Int = 1,
        note: String? = nil
    ) async throws -> Subscription {
        let encoded = Endpoint.encodeSegment(id)
        var dict: [String: Any] = ["periodMultiplier": max(1, periodMultiplier)]
        if let paymentDate, !paymentDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["paymentDate"] = paymentDate.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let amount {
            dict["amount"] = amount
        }
        if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["note"] = note.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let body = try JSONSerialization.data(withJSONObject: dict)
        let (data, _) = try await client.sendData(method: "POST", path: "/api/subscriptions/\(encoded)/renew", body: body)
        return try decodeSubscriptionEnvelope(data, fallbackMessage: "续订失败")
    }

    public func toggleStatus(id: String, isActive: Bool) async throws {
        let encoded = Endpoint.encodeSegment(id)
        let body = try JSONSerialization.data(withJSONObject: ["isActive": isActive])
        let (data, _) = try await client.sendData(method: "POST", path: "/api/subscriptions/\(encoded)/toggle-status", body: body)
        try checkOptionalSuccess(data, fallbackMessage: "状态切换失败")
    }

    public func testNotify(id: String) async throws -> String {
        let encoded = Endpoint.encodeSegment(id)
        let (data, _) = try await client.sendData(method: "POST", path: "/api/subscriptions/\(encoded)/test-notify")
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ok = obj["success"] as? Bool, !ok {
                throw APIError(message: (obj["message"] as? String) ?? "测试发送失败")
            }
            return (obj["message"] as? String) ?? "测试通知发送成功"
        }
        return "测试通知发送成功"
    }

    public func getReminders(subID: String) async throws -> [ReminderRule] {
        struct Envelope: Codable { let rules: [ReminderRule]? }
        let encoded = Endpoint.encodeSegment(subID)
        let (data, _) = try await client.sendData(method: "GET", path: "/api/subscriptions/\(encoded)/reminders")
        return (try JSONDecoder().decode(Envelope.self, from: data)).rules ?? []
    }

    public func acknowledgeRule(subID: String, ruleID: String) async throws {
        let encodedSub = Endpoint.encodeSegment(subID)
        let encodedRule = Endpoint.encodeSegment(ruleID)
        let (data, _) = try await client.sendData(
            method: "POST",
            path: "/api/subscriptions/\(encodedSub)/acknowledge/\(encodedRule)"
        )
        try checkOptionalSuccess(data, fallbackMessage: "确认提醒失败")
    }

    public func applyPresetReminders(subID: String) async throws {
        let encodedSub = Endpoint.encodeSegment(subID)
        let body = try JSONSerialization.data(withJSONObject: ["preset": true])
        let (data, _) = try await client.sendData(
            method: "POST",
            path: "/api/subscriptions/\(encodedSub)/reminders",
            body: body
        )
        try checkOptionalSuccess(data, fallbackMessage: "套用预设提醒失败")
    }

    public func replaceReminders(subID: String, rules: [ReminderRule]) async throws -> [ReminderRule] {
        struct Envelope: Decodable {
            let success: Bool?
            let message: String?
            let rules: [ReminderRule]?
        }
        let encodedSub = Endpoint.encodeSegment(subID)
        let encodedRules = try JSONEncoder().encode(rules)
        let jsonArray = (try? JSONSerialization.jsonObject(with: encodedRules)) ?? []
        let body = try JSONSerialization.data(withJSONObject: ["rules": jsonArray])
        let (data, _) = try await client.sendData(
            method: "PUT",
            path: "/api/subscriptions/\(encodedSub)/reminders",
            body: body
        )
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        if env.success == false {
            throw APIError(message: env.message ?? "保存提醒规则失败")
        }
        return env.rules ?? rules
    }

    public func updateReminderRule(subID: String, ruleID: String, payload: [String: Any]) async throws -> ReminderRule {
        struct Envelope: Decodable {
            let success: Bool?
            let message: String?
            let rule: ReminderRule?
        }
        let encodedSub = Endpoint.encodeSegment(subID)
        let encodedRule = Endpoint.encodeSegment(ruleID)
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await client.sendData(
            method: "PUT",
            path: "/api/subscriptions/\(encodedSub)/reminders/\(encodedRule)",
            body: body
        )
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        guard env.success != false, let rule = env.rule else {
            throw APIError(message: env.message ?? "更新提醒规则失败")
        }
        return rule
    }

    public func deleteReminderRule(subID: String, ruleID: String) async throws {
        let encodedSub = Endpoint.encodeSegment(subID)
        let encodedRule = Endpoint.encodeSegment(ruleID)
        let (data, _) = try await client.sendData(
            method: "DELETE",
            path: "/api/subscriptions/\(encodedSub)/reminders/\(encodedRule)"
        )
        try checkOptionalSuccess(data, fallbackMessage: "删除提醒规则失败")
    }

    public func createCategory(name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw APIError(message: "分类名称不能为空")
        }
        let body = try JSONSerialization.data(withJSONObject: ["name": trimmed])
        let (data, _) = try await client.sendData(method: "POST", path: "/api/categories", body: body)
        try checkOptionalSuccess(data, fallbackMessage: "新增分类失败")
    }

    public func updatePayment(subID: String, paymentID: String, payload: PaymentUpdatePayload) async throws {
        let encodedSub = Endpoint.encodeSegment(subID)
        let encodedPay = Endpoint.encodeSegment(paymentID)
        let body = try JSONEncoder().encode(payload)
        let (data, _) = try await client.sendData(
            method: "PUT",
            path: "/api/subscriptions/\(encodedSub)/payments/\(encodedPay)",
            body: body
        )
        try checkOptionalSuccess(data, fallbackMessage: "更新支付记录失败")
    }

    public func deletePayment(subID: String, paymentID: String) async throws {
        let encodedSub = Endpoint.encodeSegment(subID)
        let encodedPay = Endpoint.encodeSegment(paymentID)
        let (data, _) = try await client.sendData(
            method: "DELETE",
            path: "/api/subscriptions/\(encodedSub)/payments/\(encodedPay)"
        )
        try checkOptionalSuccess(data, fallbackMessage: "删除支付记录失败")
    }

    private func decodeSubscriptionEnvelope(_ data: Data, fallbackMessage: String) throws -> Subscription {
        struct Envelope: Decodable {
            let success: Bool?
            let message: String?
            let subscription: Subscription?
        }
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        guard env.success == true, let sub = env.subscription else {
            throw APIError(message: env.message ?? fallbackMessage)
        }
        return sub
    }

    private func checkOptionalSuccess(_ data: Data, fallbackMessage: String) throws {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = obj["success"] as? Bool,
           !ok {
            throw APIError(message: (obj["message"] as? String) ?? fallbackMessage)
        }
    }
}
