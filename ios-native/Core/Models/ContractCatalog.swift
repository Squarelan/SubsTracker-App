import Foundation

public struct APIContractOperation: Sendable, Equatable {
    public let repository: String
    public let method: String
    public let pathTemplate: String

    public init(repository: String, method: String, pathTemplate: String) {
        self.repository = repository
        self.method = method
        self.pathTemplate = pathTemplate
    }
}

public struct RouteContractEntry: Sendable, Equatable {
    public let id: String
    public let phase: String
    public let legacyRoute: String

    public init(id: String, phase: String, legacyRoute: String) {
        self.id = id
        self.phase = phase
        self.legacyRoute = legacyRoute
    }
}

public enum ContractCatalog {
    /// Frozen list of 30 REST operations matching `api.csv`.
    public static let apiOperations: [APIContractOperation] = [
        .init(repository: "auth", method: "POST", pathTemplate: "/api/login"),
        .init(repository: "auth", method: "POST", pathTemplate: "/api/logout"),
        .init(repository: "auth", method: "GET", pathTemplate: "/api/version"),
        .init(repository: "bootstrap", method: "GET", pathTemplate: "/api/mobile/bootstrap"),
        .init(repository: "subscription", method: "GET", pathTemplate: "/api/subscriptions"),
        .init(repository: "subscription", method: "GET", pathTemplate: "/api/subscriptions/{id}"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/subscriptions"),
        .init(repository: "subscription", method: "PUT", pathTemplate: "/api/subscriptions/{id}"),
        .init(repository: "subscription", method: "DELETE", pathTemplate: "/api/subscriptions/{id}"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/subscriptions/{id}/renew"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/subscriptions/{id}/toggle-status"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/subscriptions/{id}/test-notify"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/subscriptions/{subId}/acknowledge/{ruleId}"),
        .init(repository: "subscription", method: "GET", pathTemplate: "/api/subscriptions/{subId}/reminders"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/subscriptions/{subId}/reminders"),
        .init(repository: "subscription", method: "PUT", pathTemplate: "/api/subscriptions/{subId}/reminders"),
        .init(repository: "subscription", method: "PUT", pathTemplate: "/api/subscriptions/{subId}/reminders/{ruleId}"),
        .init(repository: "subscription", method: "DELETE", pathTemplate: "/api/subscriptions/{subId}/reminders/{ruleId}"),
        .init(repository: "subscription", method: "POST", pathTemplate: "/api/categories"),
        .init(repository: "subscription", method: "PUT", pathTemplate: "/api/subscriptions/{subId}/payments/{paymentId}"),
        .init(repository: "subscription", method: "DELETE", pathTemplate: "/api/subscriptions/{subId}/payments/{paymentId}"),
        .init(repository: "config", method: "GET", pathTemplate: "/api/config"),
        .init(repository: "config", method: "POST", pathTemplate: "/api/config"),
        .init(repository: "config", method: "POST", pathTemplate: "/api/test-notification"),
        .init(repository: "config", method: "GET", pathTemplate: "/api/backup"),
        .init(repository: "config", method: "POST", pathTemplate: "/api/restore"),
        .init(repository: "dashboard", method: "GET", pathTemplate: "/api/dashboard/stats"),
        .init(repository: "logs", method: "GET", pathTemplate: "/api/notification-logs"),
        .init(repository: "logs", method: "GET", pathTemplate: "/api/scheduler-logs"),
        .init(repository: "core/network/api_client", method: "POST", pathTemplate: "/api/auth/refresh")
    ]

    /// Frozen list of 17 routed screens matching `routes.csv`.
    public static let routedScreens: [RouteContractEntry] = [
        .init(id: "A01", phase: "P1", legacyRoute: "/splash"),
        .init(id: "A02", phase: "P1", legacyRoute: "/login"),
        .init(id: "S01", phase: "P2", legacyRoute: "/subscriptions"),
        .init(id: "S03", phase: "P2", legacyRoute: "/subscriptions/:id"),
        .init(id: "S04", phase: "P3", legacyRoute: "/subscriptions/new"),
        .init(id: "S05", phase: "P3", legacyRoute: "/subscriptions/:id/edit"),
        .init(id: "D01", phase: "P5", legacyRoute: "/dashboard"),
        .init(id: "L01", phase: "P5", legacyRoute: "/logs"),
        .init(id: "T01", phase: "P6", legacyRoute: "/settings"),
        .init(id: "T02", phase: "P6", legacyRoute: "/settings/account"),
        .init(id: "T03", phase: "P6", legacyRoute: "/settings/schedule"),
        .init(id: "T04", phase: "P6", legacyRoute: "/settings/channels"),
        .init(id: "T05", phase: "P6", legacyRoute: "/settings/channels/:id"),
        .init(id: "T06", phase: "P6", legacyRoute: "/settings/mcp"),
        .init(id: "T07", phase: "P6", legacyRoute: "/settings/backup"),
        .init(id: "T08", phase: "P4", legacyRoute: "/settings/local-notify"),
        .init(id: "T09", phase: "P6", legacyRoute: "/settings/navigation")
    ]
}
