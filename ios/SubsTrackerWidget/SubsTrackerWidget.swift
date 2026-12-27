import SwiftUI
import WidgetKit

private let kAppGroupId = "group.dev.sqdevs.substracker"
private let kSnapshotKey = "substracker_widget_snapshot"

struct WidgetUpcomingItem: Codable, Identifiable {
    let id: String
    let name: String
    let daysRemaining: Int
    let expiryDate: String
    let amountText: String
    let currency: String
    let isOverdue: Bool
    let deepLink: String
}

struct WidgetSnapshotPayload: Codable {
    let schemaVersion: Int
    let updatedAt: String
    let timezone: String
    let currencySymbol: String
    let monthlyRecurring: Double
    let monthlyPaid: Double
    let activeCount: Int
    let expiringSoonCount: Int
    let isPrivate: Bool?
    let upcomingItems: [WidgetUpcomingItem]

    static let placeholder = WidgetSnapshotPayload(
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
                expiryDate: "2026-12-29",
                amountText: "¥21.00",
                currency: "CNY",
                isOverdue: false,
                deepLink: "substracker://dashboard"
            ),
            WidgetUpcomingItem(
                id: "sample-2",
                name: "示例订阅 B",
                daysRemaining: 5,
                expiryDate: "2027-01-01",
                amountText: "$5.00",
                currency: "USD",
                isOverdue: false,
                deepLink: "substracker://dashboard"
            )
        ]
    )
}

struct SubsTrackerEntry: TimelineEntry {
    let date: Date
    let payload: WidgetSnapshotPayload?
    let isPlaceholderPreview: Bool
}

struct SubsTrackerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SubsTrackerEntry {
        SubsTrackerEntry(date: Date(), payload: .placeholder, isPlaceholderPreview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SubsTrackerEntry) -> Void) {
        let loaded = loadSnapshot()
        if context.isPreview && loaded == nil {
            completion(SubsTrackerEntry(date: Date(), payload: .placeholder, isPlaceholderPreview: true))
            return
        }
        completion(SubsTrackerEntry(date: Date(), payload: loaded, isPlaceholderPreview: false))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SubsTrackerEntry>) -> Void) {
        let payload = loadSnapshot()
        let now = Date()
        let tz = payload.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let startOfToday = calendar.startOfDay(for: now)

        var entries: [SubsTrackerEntry] = [
            SubsTrackerEntry(date: now, payload: payload, isPlaceholderPreview: false)
        ]

        // 按快照时区预生成未来 7 天零点条目，实际倒计时由 expiryDate 动态计算避免倒退。
        if payload != nil {
            for offset in 1...7 {
                if let futureMidnight = calendar.date(byAdding: .day, value: offset, to: startOfToday) {
                    entries.append(
                        SubsTrackerEntry(date: futureMidnight, payload: payload, isPlaceholderPreview: false)
                    )
                }
            }
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func loadSnapshot() -> WidgetSnapshotPayload? {
        guard let defaults = UserDefaults(suiteName: kAppGroupId),
              let raw = defaults.string(forKey: kSnapshotKey),
              !raw.isEmpty,
              let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(WidgetSnapshotPayload.self, from: data)
    }
}

private func computeDaysRemaining(for item: WidgetUpcomingItem, on entryDate: Date, timezoneId: String) -> Int {
    let tz = TimeZone(identifier: timezoneId) ?? .current
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = tz

    let datePrefix = String(item.expiryDate.prefix(10))
    let parts = datePrefix.split(separator: "-")
    if parts.count == 3,
       let y = Int(parts[0]),
       let m = Int(parts[1]),
       let d = Int(parts[2]) {
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.timeZone = tz
        if let targetDay = calendar.date(from: comps) {
            let todayStart = calendar.startOfDay(for: entryDate)
            let targetStart = calendar.startOfDay(for: targetDay)
            if let diff = calendar.dateComponents([.day], from: todayStart, to: targetStart).day {
                return diff
            }
        }
    }
    return item.daysRemaining
}

private func formatDaysBadge(_ days: Int) -> String {
    if days < 0 { return "逾期\(-days)天" }
    if days == 0 { return "今天" }
    if days == 1 { return "明天" }
    return "\(days)天"
}

private struct WidgetBackgroundModifier: ViewModifier {
    let isLockScreen: Bool

    func body(content: Content) -> some View {
        let bgColor = isLockScreen ? Color.clear : Color(red: 0.082, green: 0.098, blue: 0.137)
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) {
                bgColor
            }
        } else {
            content.background(bgColor)
        }
    }
}

struct SubsTrackerWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SubsTrackerEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            case .accessoryRectangular:
                if #available(iOSApplicationExtension 16.0, *) {
                    lockScreenView
                } else {
                    smallView
                }
            default:
                smallView
            }
        }
        .modifier(WidgetBackgroundModifier(isLockScreen: family == .accessoryRectangular))
    }

    private var emptyStateView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SubsTracker")
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
            Text("打开应用以同步")
                .font(.caption2)
                .foregroundColor(Color.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
        .widgetURL(URL(string: "substracker://dashboard"))
    }

    private var smallView: some View {
        guard let payload = entry.payload else {
            return AnyView(emptyStateView)
        }
        let isPrivate = payload.isPrivate == true
        let monthlyText = isPrivate
            ? "***"
            : String(format: "%@%.0f", payload.currencySymbol, payload.monthlyRecurring)
        let first = payload.upcomingItems.first

        return AnyView(
            VStack(alignment: .leading, spacing: 6) {
                Text("折合月费")
                    .font(.caption2)
                    .foregroundColor(Color.white.opacity(0.6))

                Text(monthlyText)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text("活跃 \(payload.activeCount) · 临期 \(payload.expiringSoonCount)")
                    .font(.caption2)
                    .foregroundColor(Color(red: 0.29, green: 0.87, blue: 0.50))
                    .lineLimit(1)

                Spacer(minLength: 2)

                if let item = first {
                    let days = computeDaysRemaining(for: item, on: entry.date, timezoneId: payload.timezone)
                    let displayName = isPrivate ? "已锁定订阅" : item.name
                    Text("\(displayName) · \(formatDaysBadge(days))")
                        .font(.caption2)
                        .foregroundColor(Color.white.opacity(0.85))
                        .lineLimit(1)
                } else {
                    Text("暂无即将到期")
                        .font(.caption2)
                        .foregroundColor(Color.white.opacity(0.5))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(14)
            .widgetURL(URL(string: "substracker://dashboard"))
        )
    }

    private var mediumView: some View {
        guard let payload = entry.payload else {
            return AnyView(emptyStateView)
        }
        let isPrivate = payload.isPrivate == true
        let monthlyText = isPrivate
            ? "***"
            : String(format: "%@%.0f", payload.currencySymbol, payload.monthlyRecurring)
        let items = Array(payload.upcomingItems.prefix(3))

        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("SubsTracker")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text("月均 \(monthlyText) · 临期 \(payload.expiringSoonCount)")
                        .font(.caption2)
                        .foregroundColor(Color.white.opacity(0.65))
                }

                if items.isEmpty {
                    Spacer()
                    Text("暂无即将到期订阅")
                        .font(.caption)
                        .foregroundColor(Color.white.opacity(0.5))
                    Spacer()
                } else {
                    ForEach(items) { item in
                        let days = computeDaysRemaining(for: item, on: entry.date, timezoneId: payload.timezone)
                        let displayName = isPrivate ? "已锁定订阅" : item.name
                        let displayAmount = isPrivate ? (item.amountText.isEmpty ? "" : "***") : item.amountText
                        let badgeColor = days <= 0
                            ? Color(red: 0.97, green: 0.44, blue: 0.44)
                            : (days <= 3
                                ? Color(red: 0.98, green: 0.75, blue: 0.14)
                                : Color(red: 0.29, green: 0.87, blue: 0.50))

                        Link(destination: URL(string: item.deepLink) ?? URL(string: "substracker://dashboard")!) {
                            HStack {
                                Text(displayName)
                                    .font(.caption)
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Spacer()
                                if !displayAmount.isEmpty {
                                    Text(displayAmount)
                                        .font(.caption2)
                                        .foregroundColor(Color.white.opacity(0.6))
                                        .lineLimit(1)
                                }
                                Text(formatDaysBadge(days))
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(badgeColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(badgeColor.opacity(0.18))
                                    .cornerRadius(6)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
        )
    }

    @available(iOSApplicationExtension 16.0, *)
    private var lockScreenView: some View {
        guard let payload = entry.payload else {
            return AnyView(
                VStack(alignment: .leading, spacing: 2) {
                    Text("SubsTracker").font(.caption2.weight(.semibold))
                    Text("打开应用以同步").font(.caption)
                }
                .widgetURL(URL(string: "substracker://dashboard"))
            )
        }
        let isPrivate = payload.isPrivate == true
        let first = payload.upcomingItems.first
        return AnyView(
            VStack(alignment: .leading, spacing: 2) {
                Text("SubsTracker")
                    .font(.caption2.weight(.semibold))
                if let item = first {
                    let days = computeDaysRemaining(for: item, on: entry.date, timezoneId: payload.timezone)
                    let displayName = isPrivate ? "临期提醒" : item.name
                    Text("\(displayName) · \(formatDaysBadge(days))")
                        .font(.caption)
                        .lineLimit(1)
                } else {
                    Text("活跃 \(payload.activeCount) 项订阅")
                        .font(.caption)
                }
            }
            .widgetURL(URL(string: "substracker://dashboard"))
        )
    }
}

@main
struct SubsTrackerWidget: Widget {
    let kind: String = "SubsTrackerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SubsTrackerTimelineProvider()) { entry in
            SubsTrackerWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("SubsTracker 订阅概览")
        .description("查看月均支出与即将到期的订阅倒计时")
        .supportedFamilies(supportedFamilies)
    }

    private var supportedFamilies: [WidgetFamily] {
        if #available(iOSApplicationExtension 16.0, *) {
            return [.systemSmall, .systemMedium, .accessoryRectangular]
        }
        return [.systemSmall, .systemMedium]
    }
}
