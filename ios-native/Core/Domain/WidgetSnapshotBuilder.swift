import Foundation
import SubsTrackerShared

/// 1:1 port of `lib/core/domain/widget_snapshot.dart`.
/// Builds a cross-platform schemaVersion=1 payload for the WidgetKit extension.
public enum WidgetSnapshotBuilder {
    public static func build(
        bootstrap: BootstrapData,
        dashboard: DashboardStats? = nil,
        now: Date = Date(),
        serverID: String? = nil,
        serverName: String? = nil,
        isLocked: Bool = false,
        urlScheme: String = AppIdentity.current.urlScheme
    ) -> WidgetSnapshotPayload {
        let tz = !bootstrap.timezone.isEmpty
            ? bootstrap.timezone
            : (dashboard?.timezone ?? "Asia/Shanghai")

        let activeSubs = bootstrap.subscriptions.filter {
            $0.isActive &&
            $0.parsedExpiryDate != nil &&
            $0.canScheduleExpiry &&
            !$0.isLifetime &&
            !$0.isUnknownMode &&
            $0.lifecycleState == "normal"
        }
        let allActiveCount = bootstrap.subscriptions.filter {
            $0.isActive && $0.lifecycleState == "normal"
        }.count
        let withDays: [(Subscription, Int)] = activeSubs.compactMap { sub in
            guard let expiry = sub.parsedExpiryDate else { return nil }
            let days = CalendarDay.daysBetween(from: now, to: expiry, timezone: tz)
            if sub.isOnce && days < 0 { return nil }
            return (sub, days)
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.0.name < rhs.0.name
        }

        let expiringSoonCount = dashboard?.activeSubscriptions.expiringSoon
            ?? withDays.filter { $0.1 >= 0 && $0.1 <= 7 }.count

        let isoFormatter = ISO8601DateFormatter()
        let updatedAt = isoFormatter.string(from: now)

        if isLocked {
            return WidgetSnapshotPayload(
                schemaVersion: 1,
                updatedAt: updatedAt,
                timezone: tz,
                currencySymbol: "¥",
                monthlyRecurring: 0,
                monthlyPaid: 0,
                activeCount: dashboard?.activeSubscriptions.active ?? allActiveCount,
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
                        deepLink: WidgetLink.subscriptions(scheme: urlScheme, serverID: serverID),
                        iconMode: "symbol",
                        iconValue: "lock",
                        iconColor: "gray"
                    )
                ]
            )
        }

        let topItems: [WidgetUpcomingItem] = withDays.prefix(5).compactMap { (sub, days) in
            guard let expiry = sub.parsedExpiryDate else { return nil }
            let amountText = sub.amount.map { CurrencyFormat.format($0, currency: sub.currency) } ?? ""
            let resolved = SubscriptionIconContract.resolve(
                fields: [sub.name, sub.customType, sub.category],
                choice: sub.iconState?.icon
            )
            return WidgetUpcomingItem(
                id: sub.id,
                name: sub.name,
                daysRemaining: days,
                expiryDate: CalendarDay.formatYYYYMMDD(expiry, timezone: tz),
                amountText: amountText,
                currency: sub.currency,
                isOverdue: days < 0,
                deepLink: WidgetLink.subscriptionDetail(id: sub.id, scheme: urlScheme, serverID: serverID),
                iconMode: resolved.mode,
                iconValue: resolved.value,
                iconColor: resolved.color
            )
        }

        let monthlyRecurring = ((dashboard?.recurringExpense.monthly ?? 0) * 100).rounded() / 100
        let monthlyPaid = ((dashboard?.monthlyExpense.amount ?? 0) * 100).rounded() / 100

        return WidgetSnapshotPayload(
            schemaVersion: 1,
            updatedAt: updatedAt,
            timezone: tz,
            currencySymbol: "¥",
            monthlyRecurring: monthlyRecurring,
            monthlyPaid: monthlyPaid,
            activeCount: dashboard?.activeSubscriptions.active ?? allActiveCount,
            expiringSoonCount: expiringSoonCount,
            isPrivate: false,
            upcomingItems: topItems
        )
    }
}
