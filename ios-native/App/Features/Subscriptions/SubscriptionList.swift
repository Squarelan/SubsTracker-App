import SwiftUI
import SubsTrackerCore

struct SubscriptionList: View {
    @ObservedObject var bootstrapStore: BootstrapStore
    @StateObject private var projection = ListProjectionCache()

    let activeProfile: ServerProfile?
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let snapshotStore: SnapshotStore
    let nowProvider: @Sendable () -> Date
    let selectedID: String?
    let onSelect: (Subscription) -> Void
    let onOpenServerPicker: () -> Void
    var onOpenHiddenTab: ((TabID) -> Void)?

    @State private var showingFilterSheet = false

    private var effectiveData: BootstrapData? {
        guard bootstrapStore.boundStamp == stamp else { return nil }
        return bootstrapStore.data
    }

    private var timezone: String {
        effectiveData?.timezone ?? "Asia/Shanghai"
    }

    private var currentSubtitle: String {
        guard effectiveData != nil else { return "" }
        if let sync = bootstrapStore.lastSyncedAt {
            let prefix = bootstrapStore.offlineError != nil ? "离线 · 上次同步 " : "同步于 "
            return "\(prefix)\(CalendarDay.formatShortTime(sync))"
        }
        return bootstrapStore.offlineError != nil ? "离线 · 暂无缓存" : ""
    }

    var body: some View {
        let _ = projection.updateIfNeeded(
            dataVersion: bootstrapStore.boundStamp == stamp ? bootstrapStore.dataVersion : -2,
            subscriptions: effectiveData?.subscriptions ?? [],
            serverCategories: effectiveData?.categories ?? [],
            timezone: timezone,
            filter: bootstrapStore.filter,
            query: bootstrapStore.searchQuery,
            now: nowProvider()
        )
        let snap = projection.snapshot
        let items = projection.filteredItems

        List {
            if let offlineError = bootstrapStore.offlineError, effectiveData != nil {
                Section {
                    StatusBanner(
                        icon: "wifi.slash",
                        text: "\(activeProfile?.name ?? "当前实例") · \(currentSubtitle)（\(offlineError)）",
                        tint: .orange,
                        actionTitle: "重试",
                        action: refresh
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickFilterButton(tab: .allActive, count: snap.activeCount, tint: .accentColor)
                        quickFilterButton(tab: .dueSoon, count: snap.dueSoonCount, tint: .orange)
                        quickFilterButton(tab: .overdue, count: snap.overdueCount, tint: .red)
                        quickFilterButton(tab: .inactive, count: snap.inactiveCount, tint: .secondary)
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                .listRowBackground(Color.clear)
            }

            if bootstrapStore.filter.activeExtraCount > 0 {
                Section {
                    HStack {
                        Text(activeExtraSummary(count: items.count))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("清除筛选") {
                            bootstrapStore.clearFilterAndQuery()
                        }
                        .font(.footnote.weight(.medium))
                    }
                }
            }

            if effectiveData == nil && bootstrapStore.isRefreshing {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("正在加载订阅…")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                }
            } else if effectiveData == nil, let err = bootstrapStore.offlineError {
                Section {
                    EmptyStateView(
                        systemImage: "wifi.exclamationmark",
                        title: "加载订阅失败",
                        description: err,
                        actionTitle: "重试",
                        action: refresh
                    )
                    .listRowBackground(Color.clear)
                }
            } else if (effectiveData?.subscriptions ?? []).isEmpty {
                Section {
                    EmptyStateView(
                        systemImage: "tray",
                        title: "当前实例暂无订阅",
                        description: "P3 将开放原生新建与克隆表单；当前为 P2 只读竖切片。",
                        actionTitle: "刷新",
                        action: refresh
                    )
                    .listRowBackground(Color.clear)
                }
            } else if items.isEmpty {
                Section {
                    EmptyStateView(
                        systemImage: "line.3.horizontal.decrease.circle",
                        title: "没有符合条件的订阅",
                        description: "尝试修改搜索关键字或清空筛选条件。",
                        actionTitle: "清除筛选",
                        action: { bootstrapStore.clearFilterAndQuery() }
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(items) { item in
                        Button {
                            onSelect(item.subscription)
                        } label: {
                            subscriptionRow(item)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            selectedID == item.id
                                ? Color.accentColor.opacity(0.12)
                                : Color(.secondarySystemGroupedBackground)
                        )
                        .contextMenu {
                            Button {
                                onSelect(item.subscription)
                            } label: {
                                Label("查看详情", systemImage: "doc.text")
                            }
                            Button(action: refresh) {
                                Label("刷新列表", systemImage: "arrow.clockwise")
                            }
                        }
                        .accessibilityIdentifier("sub_row_\(item.id)")
                    }
                } header: {
                    HStack {
                        Text(activeProfile?.name ?? "订阅列表")
                        Spacer()
                        if !currentSubtitle.isEmpty {
                            Text(currentSubtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("订阅")
        .navigationBarTitleDisplayMode(.large)
        .searchable(
            text: $bootstrapStore.searchQuery,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "搜索名称、分类、类型或备注"
        )
        .refreshable {
            refresh()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingFilterSheet = true
                } label: {
                    Image(systemName: bootstrapStore.filter.activeExtraCount > 0
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("筛选与排序")
                .accessibilityIdentifier("sub_filter_button")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(action: refresh) {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Button(action: onOpenServerPicker) {
                        Label("切换实例（\(activeProfile?.name ?? "未选择")）", systemImage: "server.rack")
                    }
                    if let onOpenHiddenTab {
                        Divider()
                        Button { onOpenHiddenTab(.dashboard) } label: {
                            Label("仪表盘", systemImage: TabID.dashboard.systemImage)
                        }
                        Button { onOpenHiddenTab(.logs) } label: {
                            Label("日志", systemImage: TabID.logs.systemImage)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多操作")
                .accessibilityIdentifier("sub_more_button")
            }
        }
        .sheet(isPresented: $showingFilterSheet) {
            FilterSheet(
                snapshot: snap,
                activeQuery: bootstrapStore.searchQuery,
                initialFilter: bootstrapStore.filter,
                onApply: { next in
                    bootstrapStore.filter = next
                }
            )
        }
    }

    private func refresh() {
        bootstrapStore.refresh(coordinator: coordinator, snapshotStore: snapshotStore, nowProvider: nowProvider)
    }

    private func quickFilterButton(tab: SubscriptionQuickTab, count: Int, tint: Color) -> some View {
        let isSelected = bootstrapStore.filter.tab == tab
        return Button {
            bootstrapStore.filter.tab = tab
        } label: {
            HStack(spacing: 5) {
                Text(tab.title)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? tint : Color(.secondarySystemGroupedBackground),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_tab_\(tab.rawValue)")
    }

    private func activeExtraSummary(count: Int) -> String {
        var parts: [String] = []
        if let cat = bootstrapStore.filter.category { parts.append("分类：\(cat)") }
        if let mode = bootstrapStore.filter.mode { parts.append("模式：\(mode == "cycle" ? "循环" : "重置")") }
        if bootstrapStore.filter.sortOrder == .nameAsc { parts.append("按名称") }
        if bootstrapStore.filter.sortOrder == .amountDesc { parts.append("按金额") }
        parts.append("共 \(count) 项")
        return parts.joined(separator: " · ")
    }

    private func subscriptionRow(_ item: SubscriptionListItem) -> some View {
        let sub = item.subscription
        let color = Appearance.statusColor(isActive: sub.isActive, daysLeft: item.daysLeft)
        let expiryText = sub.parsedExpiryDate.map { CalendarDay.formatYYYYMMDD($0, timezone: timezone) } ?? sub.expiryDate

        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 4, height: 38)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(sub.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !sub.category.isEmpty {
                        Text(sub.category)
                    }
                    Text(sub.periodLabel)
                    if sub.useLunar {
                        Text("农历")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Text(expiryText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                if sub.amount != nil {
                    Text(CurrencyFormat.format(sub.amount, currency: sub.currency))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                } else {
                    Text("未定价")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(Appearance.statusLabel(isActive: sub.isActive, daysLeft: item.daysLeft))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
