import SwiftUI
import WidgetKit
import SubsTrackerShared

@main
struct SubsTrackerNativeWidget: Widget {
    let kind: String = "SubsTrackerNativeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            WidgetEntryView(entry: entry)
        }
        .configurationDisplayName("SubsTracker 订阅概览")
        .description("展示活跃订阅数与即将到期提醒")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
