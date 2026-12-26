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
        upcomingItems: [
            WidgetUpcomingItem(
                id: "sample-1",
                name: "iCloud+",
                daysRemaining: 2,
                expiryDate: "2026-12-29",
                amountText: "¥21.00",
                currency: "CNY",
                isOverdue: false,
                deepLink: "substracker://dashboard"
            ),
            WidgetUpcomingItem(
                id: "sample-2",
                name: "VPS 节点",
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
    let payload: WidgetSnapshotPayload
    let dayOffset: Int
}

struct SubsTrackerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SubsTrackerEntry {
        SubsTrackerEntry(date: Date(), payload: .placeholder, dayOffset: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (SubsTrackerEntry) -> Void) {
        let payload = loadSnapshot() ?? .placeholder
        completion(SubsTrackerEntry(date: Date(), payload: payload, dayOffset: 0))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SubsTrackerEntry>) -> Void) {
        let payload = loadSnapshot() ?? .placeholder
        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)

        var entries: [SubsTrackerEntry] = [
            SubsTrackerEntry(date: now, payload: payload, dayOffset: 0)
        ]

        // 预生成未来 7 天零点条目，确保即使后台未唤醒倒计时也能自然递减。
        for offset in 1...7 {
            if let futureMidnight = calendar.date(byAdding: .day, value: offset, to: startOfToday) {
                entries.append(
                    SubsTrackerEntry(date: futureMidnight, payload: payload, dayOffset: offset)
                )
            }
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func loadSnapshot() -> WidgetSnapshotPayload? {
        guard let defaults = UserDefaults(suiteName: kAppGroupId),
              let raw = defaults.string(forKey: kSnapshotKey),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(WidgetSnapshotPayload.self, from: data)
    }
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

    private var smallView: some View {
        let monthlyText = String(format: "%@%.0f", entry.payload.currencySymbol, entry.payload.monthlyRecurring)
        let first = entry.payload.upcomingItems.first

        return VStack(alignment: .leading, spacing: 6) {
            Text("月均折算")
                .font(.caption2)
                .foregroundColor(Color.white.opacity(0.6))

            Text(monthlyText)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .minimumScaleFactor(0.7)
                .lineLimit(1)

            Text("活跃 \(entry.payload.activeCount) · 临期 \(entry.payload.expiringSoonCount)")
                .font(.caption2)
                .foregroundColor(Color(red: 0.29, green: 0.87, blue: 0.50))
                .lineLimit(1)

            Spacer(minLength: 2)

            if let item = first {
                let adjusted = item.daysRemaining - entry.dayOffset
                Text("\(item.name) · \(formatDaysBadge(adjusted))")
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
    }

    private var mediumView: some View {
        let monthlyText = String(format: "%@%.0f", entry.payload.currencySymbol, entry.payload.monthlyRecurring)
        let items = Array(entry.payload.upcomingItems.prefix(3))

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SubsTracker")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                Text("月均 \(monthlyText) · 临期 \(entry.payload.expiringSoonCount)")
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
                    let adjusted = item.daysRemaining - entry.dayOffset
                    let badgeColor = adjusted <= 0
                        ? Color(red: 0.97, green: 0.44, blue: 0.44)
                        : (adjusted <= 3
                            ? Color(red: 0.98, green: 0.75, blue: 0.14)
                            : Color(red: 0.29, green: 0.87, blue: 0.50))

                    Link(destination: URL(string: item.deepLink) ?? URL(string: "substracker://dashboard")!) {
                        HStack {
                            Text(item.name)
                                .font(.caption)
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer()
                            if !item.amountText.isEmpty {
                                Text(item.amountText)
                                    .font(.caption2)
                                    .foregroundColor(Color.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                            Text(formatDaysBadge(adjusted))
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
    }

    @available(iOSApplicationExtension 16.0, *)
    private var lockScreenView: some View {
        let first = entry.payload.upcomingItems.first
        return VStack(alignment: .leading, spacing: 2) {
            Text("SubsTracker")
                .font(.caption2.weight(.semibold))
            if let item = first {
                let adjusted = item.daysRemaining - entry.dayOffset
                Text("\(item.name) · \(formatDaysBadge(adjusted))")
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Text("活跃 \(entry.payload.activeCount) 项订阅")
                    .font(.caption)
            }
        }
        .widgetURL(URL(string: "substracker://dashboard"))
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
