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

    public func getReminders(subID: String) async throws -> [ReminderRule] {
        struct Envelope: Codable { let rules: [ReminderRule]? }
        let encoded = Endpoint.encodeSegment(subID)
        let (data, _) = try await client.sendData(method: "GET", path: "/api/subscriptions/\(encoded)/reminders")
        return (try JSONDecoder().decode(Envelope.self, from: data)).rules ?? []
    }
}
