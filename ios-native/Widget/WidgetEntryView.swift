import SwiftUI
import WidgetKit
import SubsTrackerShared

struct WidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SubsTrackerWidgetEntry

    var body: some View {
        let content = Group {
            if let payload = entry.payload {
                if payload.isPrivate == true {
                    privateView(payload: payload)
                } else {
                    snapshotView(payload: payload)
                }
            } else {
                emptyView
            }
        }

        content
            .containerBackground(for: .widget) {
                Color(.systemBackground)
            }
    }

    private var emptyView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("SubsTracker", systemImage: "square.stack.3d.up")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("暂无订阅快照")
                .font(.headline)
            Text("打开主应用同步后显示")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func privateView(payload: WidgetSnapshotPayload) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("已锁定", systemImage: "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("活跃 \(payload.activeCount) · 临期 \(payload.expiringSoonCount)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text("解锁主应用以查看详情")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func snapshotView(payload: WidgetSnapshotPayload) -> some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("活跃 \(payload.activeCount) · 临期 \(payload.expiringSoonCount)")
                    .font(.caption.weight(.semibold))
                if let first = payload.upcomingItems.first {
                    Text(first.name)
                        .font(.headline)
                        .lineLimit(1)
                        .privacySensitive()
                    Text(first.expiryDate)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .privacySensitive()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SubsTracker")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(payload.currencySymbol)\(String(format: "%.0f", payload.monthlyRecurring))")
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .privacySensitive()
                    Text("月均 · 活跃 \(payload.activeCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .privacySensitive()
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(payload.upcomingItems.prefix(3)) { item in
                        HStack {
                            Text(item.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .privacySensitive()
                            Spacer()
                            Text(item.expiryDate)
                                .font(.caption2)
                                .foregroundStyle(item.isOverdue ? .red : .secondary)
                                .monospacedDigit()
                                .privacySensitive()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Text("SubsTracker")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(payload.expiringSoonCount)")
                    .font(.largeTitle.weight(.bold))
                    .monospacedDigit()
                    .privacySensitive()
                Text("7 天内到期")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("活跃 \(payload.activeCount)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
