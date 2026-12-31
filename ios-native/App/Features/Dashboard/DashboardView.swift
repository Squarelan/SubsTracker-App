import SwiftUI
#if canImport(Charts)
import Charts
#endif
import SubsTrackerCore

enum DashboardRoute: Hashable {
    case due7
    case detail(subID: String)
}

/// D01: Native SwiftUI dashboard with Swift Charts (iOS 16+) and accessible bar-table fallback (iOS 15).
/// Keeps its own local navigation stack so due7 drill-down never modifies the Subscriptions tab's private filters.
struct DashboardView: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @ObservedObject var dashboardStore: DashboardStore
    @ObservedObject var bootstrapStore: BootstrapStore
    let activeProfile: ServerProfile?
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let snapshotStore: SnapshotStore
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let nowProvider: @Sendable () -> Date
    var isEmbeddedInSplit: Bool = false
    var onSyncDeviceReminders: (() async -> ReconcileSummary?)? = nil

    @State private var path: [DashboardRoute] = []
    @State private var breakdownMode: Int = 0 // 0 = 分类, 1 = 类型
    @State private var missingSubAlert: String?

    private var timezone: String {
        dashboardStore.stats?.timezone ?? bootstrapStore.data?.timezone ?? "Asia/Shanghai"
    }

    var body: some View {
        NavigationStack(path: $path) {
            dashboardContent
                .navigationDestination(for: DashboardRoute.self) { route in
                    destinationView(route)
                }
        }
        .onChange(of: stamp) { _, _ in
            path.removeAll()
        }
        .onChange(of: bootstrapStore.dataVersion) { _, _ in
            guard stamp != nil else { return }
            dashboardStore.refresh(coordinator: coordinator, nowProvider: nowProvider)
        }
        .alert(
            "无法打开订阅",
            isPresented: Binding(
                get: { missingSubAlert != nil },
                set: { if !$0 { missingSubAlert = nil } }
            )
        ) {
            Button("关闭", role: .cancel) { missingSubAlert = nil }
        } message: {
            Text(missingSubAlert ?? "")
        }
    }

    @ViewBuilder
    private func destinationView(_ route: DashboardRoute) -> some View {
        switch route {
        case .due7:
            DashboardDue7View(
                bootstrapStore: bootstrapStore,
                dashboardStore: dashboardStore,
                timezone: timezone,
                nowProvider: nowProvider,
                onSelect: { subID in
                    path.append(.detail(subID: subID))
                }
            )
        case .detail(let subID):
            SubscriptionDetail(
                subscriptionID: subID,
                fallback: bootstrapStore.data?.subscriptions.first(where: { $0.id == subID }),
                timezone: timezone,
                stamp: stamp,
                coordinator: coordinator,
                bootstrapStore: bootstrapStore,
                snapshotStore: snapshotStore,
                unknownWriteTracker: unknownWriteTracker,
                nowProvider: nowProvider,
                onReturnToList: { if !path.isEmpty { path.removeLast() } },
                onDeleted: { if !path.isEmpty { path.removeLast() } },
                onCloned: { cloned in
                    if !path.isEmpty { path.removeLast() }
                    path.append(.detail(subID: cloned.id))
                },
                onSyncDeviceReminders: onSyncDeviceReminders
            )
        }
    }

    private var dashboardContent: some View {
        Group {
            if let stats = dashboardStore.stats {
                statsList(stats)
            } else if dashboardStore.isRefreshing {
                ProgressView("正在加载仪表盘…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = dashboardStore.offlineError {
                EmptyStateView(
                    systemImage: "wifi.exclamationmark",
                    title: "暂无离线统计快照",
                    description: err,
                    actionTitle: "重试",
                    action: refresh
                )
            } else {
                EmptyStateView(
                    systemImage: "chart.bar",
                    title: "暂无统计数据",
                    description: "下拉或点击刷新以拉取实例支出与续订统计。",
                    actionTitle: "刷新",
                    action: refresh
                )
            }
        }
        .navigationTitle("仪表盘")
        .navigationBarTitleDisplayMode(isEmbeddedInSplit ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: refresh) {
                    if dashboardStore.isRefreshing {
                        ProgressView()
                    } else {
                        Label("刷新", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                }
                .accessibilityLabel("刷新仪表盘")
                .accessibilityIdentifier("dashboard_refresh_button")
            }
        }
    }

    @ViewBuilder
    private func statsList(_ stats: DashboardStats) -> some View {
        List {
            if let err = dashboardStore.offlineError {
                Section {
                    StatusBanner(
                        icon: "wifi.slash",
                        text: "离线快照：\(activeProfile?.name ?? "") · 刷新失败（\(err)）",
                        tint: .orange,
                        actionTitle: "重试",
                        action: refresh
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            Section {
                healthAndFXRow(stats)
            } header: {
                HStack {
                    Text(activeProfile?.name ?? "当前实例")
                    Spacer()
                    Text(dashboardStore.lastSyncedAt.map { "同步于 \(CalendarDay.formatShortTime($0, timezone: timezone))" } ?? "同步中")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                        .monospacedDigit()
                }
            }

            Section("费用概览") {
                kpiGrid(stats)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }

            Section {
                if layoutMetrics.chartsSideBySide {
                    HStack(alignment: .top, spacing: 16) {
                        breakdownPanel(title: "按分类", slices: stats.expenseByCategory)
                        Divider()
                        breakdownPanel(title: "按类型", slices: stats.expenseByType)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("dashboard_side_by_side_charts")
                } else {
                    Picker("维度", selection: $breakdownMode) {
                        Text("按分类").tag(0)
                        Text("按类型").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("dashboard_breakdown_picker")

                    let slices = breakdownMode == 0 ? stats.expenseByCategory : stats.expenseByType
                    if slices.isEmpty {
                        Text("暂无分项支出数据")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(slices) { slice in
                            VStack(spacing: 9) {
                                breakdownSliceRow(slice)
                                ProgressView(value: min(1, max(0, Double(slice.percentage) / 100)))
                                    .tint(.accentColor)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 6)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            } header: {
                Text("支出分布")
            }

            Section("7 天内到期（含今天）") {
                if stats.upcomingRenewals.isEmpty {
                    Text("未来 7 天内暂无到期订阅")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(stats.upcomingRenewals) { item in
                        let now = nowProvider()
                        let freshSameDay = {
                            if let asOfRaw = stats.asOf, let asOfDate = DateParsing.parseISO8601(asOfRaw) {
                                return CalendarDay.calendarDayKey(for: asOfDate, timezone: timezone) == CalendarDay.calendarDayKey(for: now, timezone: timezone)
                            }
                            if let savedAt = dashboardStore.lastSyncedAt {
                                return CalendarDay.calendarDayKey(for: savedAt, timezone: timezone) == CalendarDay.calendarDayKey(for: now, timezone: timezone)
                            }
                            return true
                        }()
                        let display = CalendarDay.upcomingDisplay(
                            rawDate: item.expiryDate,
                            fallbackDays: item.daysRemaining,
                            timezone: timezone,
                            now: now,
                            snapshotFreshSameDay: freshSameDay
                        )
                        Button {
                            openSubscription(subID: item.subID, name: item.name)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(item.isOnce ? "\(display.subtitle) · 一次性" : display.subtitle)
                                        .font(.caption)
                                        .foregroundStyle((display.days ?? 99) <= 2 ? .orange : .secondary)
                                        .monospacedDigit()
                                }
                                Spacer()
                                upcomingPriceView(item)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .accessibilityIdentifier("dashboard_upcoming_row_\(item.id)")
                    }
                }
            }

            Section("最近 7 天付款记录") {
                if stats.recentPayments.isEmpty {
                    Text("最近 7 天暂无付款记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(stats.recentPayments) { pay in
                        let paidAt = CalendarDay.displayDate(pay.date, timezone: timezone, includeTime: true)
                        let baseSubtitle = pay.note.isEmpty ? paidAt : "\(paidAt) · \(pay.note)"
                        let subtitle = pay.subscriptionPurged ? "\(baseSubtitle) · 原订阅已清理" : baseSubtitle
                        Button {
                            guard !pay.subscriptionPurged else { return }
                            openSubscription(subID: pay.subID, name: pay.name)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(pay.name)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer()
                                Text(CurrencyFormat.format(pay.amount, currency: pay.currency))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(pay.subscriptionPurged)
                        .hoverEffect(.highlight)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            refresh()
        }
    }

    @ViewBuilder
    private func healthAndFXRow(_ stats: DashboardStats) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let sch = stats.schedulerStatus {
                let ok = sch.status == "ok"
                HStack(spacing: 6) {
                    Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .orange)
                    Text("调度状态：\(schedulerStatusLabel(sch.status))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let ts = sch.lastRunAt, !ts.isEmpty {
                        Text(CalendarDay.displayDate(ts, timezone: timezone, includeTime: true))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            let fx = stats.exchangeRatesMeta
            if !fx.source.isEmpty || fx.date != nil {
                Text("汇率折算：\(fx.provider ?? fx.source)\(fx.date.map { " · \($0)" } ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func kpiGrid(_ stats: DashboardStats) -> some View {
        let count = max(1, layoutMetrics.dashboardMetricColumns)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
        return LazyVGrid(columns: cols, spacing: 10) {
            kpiCard(
                title: "本月实付", icon: "calendar",
                value: CurrencyFormat.format(stats.monthlyExpense.amount, currency: "CNY"),
                subtitle: trendText(stats.monthlyExpense),
                tint: .blue
            )
            kpiCard(
                title: "年度实付", icon: "chart.bar.fill",
                value: CurrencyFormat.format(stats.yearlyExpense.amount, currency: "CNY"),
                subtitle: "月均 \(CurrencyFormat.format(stats.yearlyExpense.monthlyAverage, currency: "CNY"))",
                tint: .indigo
            )
            kpiCard(
                title: "折合每月", icon: "repeat",
                value: stats.recurringExpense.pricedCount > 0
                    ? CurrencyFormat.format(stats.recurringExpense.monthly, currency: "CNY")
                    : "暂无已定价",
                subtitle: stats.recurringExpense.pricedCount > 0
                    ? "年化 \(CurrencyFormat.format(stats.recurringExpense.yearly, currency: "CNY"))"
                    : "添加金额后自动折算",
                tint: .teal
            )
            Button {
                path.append(.due7)
            } label: {
                kpiCard(
                    title: "活跃 / 临期", icon: "clock.fill",
                    value: "\(stats.activeSubscriptions.active) / \(stats.activeSubscriptions.expiringSoon)",
                    subtitle: "7 天内到期 ›",
                    tint: stats.activeSubscriptions.expiringSoon > 0 ? .orange : .green
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dashboard_due7_button")
            .hoverEffect(.highlight)
        }
    }

    @ViewBuilder
    private func breakdownPanel(title: String, slices: [ExpenseSlice]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            if slices.isEmpty {
                Text("暂无数据")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                breakdownChart(slices)
                ForEach(slices) { slice in
                    breakdownSliceRow(slice)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breakdownSliceRow(_ slice: ExpenseSlice) -> some View {
        HStack {
            Text(slice.label)
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(slice.percentage)%")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(CurrencyFormat.format(slice.amount, currency: "CNY"))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
    }

    private func kpiCard(title: String, icon: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func breakdownChart(_ slices: [ExpenseSlice]) -> some View {
        #if canImport(Charts)
        Chart(slices) { slice in
            BarMark(
                x: .value("金额", slice.amount),
                y: .value("项", slice.label)
            )
            .cornerRadius(4)
            .foregroundStyle(Color.accentColor.gradient)
        }
        .chartYAxis { AxisMarks(position: .leading) { AxisValueLabel() } }
        .frame(height: max(144, CGFloat(slices.count * 44)))
        .padding(.vertical, 6)
        .accessibilityIdentifier("dashboard_swift_chart")
        #else
        fallbackBarChart(slices)
        #endif
    }

    private func fallbackBarChart(_ slices: [ExpenseSlice]) -> some View {
        let maxAmt = max(slices.map(\.amount).max() ?? 1, 1)
        return VStack(spacing: 8) {
            ForEach(slices) { slice in
                HStack(spacing: 8) {
                    Text(slice.label)
                        .font(.caption)
                        .frame(width: 64, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.accentColor)
                            .frame(width: max(4, geo.size.width * CGFloat(slice.amount / maxAmt)), height: 12)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 16)
                }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func upcomingPriceView(_ item: DashboardUpcomingItem) -> some View {
        switch item.priceState {
        case .unpriced:
            Text("未定价")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .zero:
            Text(CurrencyFormat.format(item.amount ?? 0, currency: item.currency))
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .monospacedDigit()
        case .priced:
            if let amount = item.amount {
                Text(CurrencyFormat.format(amount, currency: item.currency))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            } else {
                Text("价格待确认")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .none:
            if let amount = item.amount, amount > 0 {
                Text(CurrencyFormat.format(amount, currency: item.currency))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            } else if let sid = item.subID,
                      let sub = bootstrapStore.data?.subscriptions.first(where: { $0.id == sid }) {
                if let subAmt = sub.amount {
                    Text(CurrencyFormat.format(subAmt, currency: sub.currency))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                } else {
                    Text("未定价")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("价格待确认")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func openSubscription(subID: String?, name: String) {
        if let subID, !subID.isEmpty {
            path.append(.detail(subID: subID))
            return
        }
        let matches = (bootstrapStore.data?.subscriptions ?? []).filter { $0.name == name }
        if matches.count == 1 {
            path.append(.detail(subID: matches[0].id))
        } else {
            missingSubAlert = "未能在当前实例唯一匹配「\(name)」，该订阅可能已删除或存在同名项。"
        }
    }

    private func refresh() {
        dashboardStore.refresh(coordinator: coordinator, nowProvider: nowProvider)
    }

    private func trendText(_ m: MonthlyExpense) -> String {
        if m.trendDirection == "up" { return "较上月 +\(String(format: "%.1f", abs(m.trend)))%" }
        if m.trendDirection == "down" { return "较上月 -\(String(format: "%.1f", abs(m.trend)))%" }
        return "较上月持平"
    }

    private func schedulerStatusLabel(_ status: String) -> String {
        switch status.lowercased() {
        case "ok": return "正常"
        case "partial": return "部分失败"
        case "skipped": return "已跳过"
        case "error": return "异常"
        default: return status
        }
    }
}

private struct DashboardDue7View: View {
    @ObservedObject var bootstrapStore: BootstrapStore
    @ObservedObject var dashboardStore: DashboardStore
    let timezone: String
    let nowProvider: @Sendable () -> Date
    let onSelect: (String) -> Void

    @State private var trackedIDs: Set<String> = []
    @State private var movedOutMessage: String?

    private var currentDue7: [(Subscription, Int)] {
        let now = nowProvider()
        return (bootstrapStore.data?.subscriptions ?? []).compactMap { sub in
            guard sub.isActive, let exp = sub.parsedExpiryDate else { return nil }
            let days = CalendarDay.daysBetween(from: now, to: exp, timezone: timezone)
            guard (0...7).contains(days) else { return nil }
            return (sub, days)
        }.sorted { $0.1 < $1.1 }
    }

    var body: some View {
        List {
            if let movedOutMessage {
                Section {
                    StatusBanner(icon: "checkmark.circle.fill", text: movedOutMessage, tint: .green)
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            if currentDue7.isEmpty {
                EmptyStateView(
                    systemImage: "checkmark.circle",
                    title: "暂无 7 天内到期订阅",
                    description: "所有活跃订阅到期时间均在 7 天之后。"
                )
            } else {
                ForEach(currentDue7, id: \.0.id) { sub, days in
                    Button {
                        onSelect(sub.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sub.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("\(sub.category.isEmpty ? "未分类" : sub.category) · \(CalendarDay.formatCountdown(daysRemaining: days))")
                                    .font(.caption)
                                    .foregroundStyle(days <= 2 ? .orange : .secondary)
                            }
                            Spacer()
                            if sub.amount != nil {
                                Text(CurrencyFormat.format(sub.amount, currency: sub.currency))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("due7_row_\(sub.id)")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("7 天内到期")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let nowIDs = Set(currentDue7.map(\.0.id))
            if !trackedIDs.isEmpty && trackedIDs.subtracting(nowIDs).isEmpty == false {
                movedOutMessage = "部分订阅已完成续订，已移出当前筛选。"
            }
            trackedIDs = nowIDs
        }
    }
}
