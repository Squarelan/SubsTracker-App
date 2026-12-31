import Foundation

public struct WidgetUpcomingItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let daysRemaining: Int
    public let expiryDate: String
    public let amountText: String
    public let currency: String
    public let isOverdue: Bool
    public let deepLink: String
    public let iconMode: String?
    public let iconValue: String?
    public let iconColor: String?

    public init(
        id: String,
        name: String,
        daysRemaining: Int,
        expiryDate: String,
        amountText: String,
        currency: String,
        isOverdue: Bool,
        deepLink: String,
        iconMode: String? = nil,
        iconValue: String? = nil,
        iconColor: String? = nil
    ) {
        self.id = id
        self.name = name
        self.daysRemaining = daysRemaining
        self.expiryDate = expiryDate
        self.amountText = amountText
        self.currency = currency
        self.isOverdue = isOverdue
        self.deepLink = deepLink
        self.iconMode = iconMode
        self.iconValue = iconValue
        self.iconColor = iconColor
    }
}

public struct WidgetSnapshotPayload: Codable, Equatable, Sendable {
    public static let storageKey = "substracker_widget_snapshot"

    public let schemaVersion: Int
    public let updatedAt: String
    public let timezone: String
    public let currencySymbol: String
    public let monthlyRecurring: Double
    public let monthlyPaid: Double
    public let activeCount: Int
    public let expiringSoonCount: Int
    public let isPrivate: Bool?
    public let upcomingItems: [WidgetUpcomingItem]

    public init(
        schemaVersion: Int = 1,
        updatedAt: String,
        timezone: String,
        currencySymbol: String,
        monthlyRecurring: Double,
        monthlyPaid: Double,
        activeCount: Int,
        expiringSoonCount: Int,
        isPrivate: Bool? = false,
        upcomingItems: [WidgetUpcomingItem]
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.timezone = timezone
        self.currencySymbol = currencySymbol
        self.monthlyRecurring = monthlyRecurring
        self.monthlyPaid = monthlyPaid
        self.activeCount = activeCount
        self.expiringSoonCount = expiringSoonCount
        self.isPrivate = isPrivate
        self.upcomingItems = upcomingItems
    }

    public static let placeholder = WidgetSnapshotPayload(
        schemaVersion: 1,
        updatedAt: "",
        timezone: "Asia/Shanghai",
        currencySymbol: "¥",
        monthlyRecurring: 128,
        monthlyPaid: 68,
        activeCount: 8,
        expiringSoonCount: 2,
        isPrivate: false,
        upcomingItems: [
            WidgetUpcomingItem(
                id: "sample-1",
                name: "示例订阅 A",
                daysRemaining: 2,
                expiryDate: "2026-12-30",
                amountText: "¥21.00",
                currency: "CNY",
                isOverdue: false,
                deepLink: WidgetLink.dashboard(scheme: AppIdentity.productionURLScheme)
            ),
            WidgetUpcomingItem(
                id: "sample-2",
                name: "示例订阅 B",
                daysRemaining: 5,
                expiryDate: "2027-01-02",
                amountText: "$5.00",
                currency: "USD",
                isOverdue: false,
                deepLink: WidgetLink.dashboard(scheme: AppIdentity.productionURLScheme)
            )
        ]
    )

    public func redactedForLock(scheme: String = AppIdentity.productionURLScheme) -> WidgetSnapshotPayload {
        WidgetSnapshotPayload(
            schemaVersion: schemaVersion,
            updatedAt: updatedAt,
            timezone: timezone,
            currencySymbol: currencySymbol,
            monthlyRecurring: 0,
            monthlyPaid: 0,
            activeCount: activeCount,
            expiringSoonCount: expiringSoonCount,
            isPrivate: true,
            upcomingItems: [
                WidgetUpcomingItem(
                    id: "locked",
                    name: "应用已锁定",
                    daysRemaining: 0,
                    expiryDate: "",
                    amountText: "•••",
                    currency: "",
                    isOverdue: false,
                    deepLink: WidgetLink.subscriptions(scheme: scheme),
                    iconMode: "symbol",
                    iconValue: "lock",
                    iconColor: "gray"
                )
            ]
        )
    }

    public func encodeJSON() throws -> String {
        let data = try JSONEncoder().encode(self)
        guard let string = String(data: data, encoding: .utf8) else {
            throw EncodingError.invalidValue(
                data,
                EncodingError.Context(codingPath: [], debugDescription: "UTF-8 conversion failed")
            )
        }
        return string
    }

    public static func decodeJSON(_ raw: String) -> WidgetSnapshotPayload? {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshotPayload.self, from: data)
    }
}
