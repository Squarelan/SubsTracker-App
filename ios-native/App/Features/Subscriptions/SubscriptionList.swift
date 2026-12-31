import SwiftUI
import SubsTrackerCore

struct SubscriptionList: View {
    @ObservedObject var bootstrapStore: BootstrapStore
    @StateObject private var projection = ListProjectionCache()

    let activeProfile: ServerProfile?
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let snapshotStore: SnapshotStore
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let nowProvider: @Sendable () -> Date
    let selectedID: String?
    let onSelect: (Subscription) -> Void
    let onOpenServerPicker: () -> Void
    var isEmbeddedInSplit: Bool = false
    var hiddenTabs: [TabID] = []
    var onOpenHiddenTab: ((TabID) -> Void)? = nil
    var onSelectAnchorChanged: ((String?) -> Void)? = nil
    var onDataMutated: (() -> Void)? = nil

    @State private var showingFilterSheet = false
    @State private var showingCreateSheet = false
    @State private var isSearchPresented = false
    @State private var editingSubID: String?
    @State private var cloneSource: Subscription?
    @State private var renewingSub: Subscription?
    @State private var highlightedID: String?
    @State private var actionFeedback: String?
    @State private var actionError: String?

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
            return "\(prefix)\(CalendarDay.formatShortTime(sync, timezone: timezone))"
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

        ScrollViewReader { proxy in
            List {
                if let actionFeedback {
                    Section {
                        StatusBanner(icon: "checkmark.circle.fill", text: actionFeedback, tint: .green)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                }
                if let actionError {
                    Section {
                        StatusBanner(icon: "exclamationmark.triangle.fill", text: actionError, tint: .red)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                }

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
                            description: "点击下方按钮或右上角加号创建第一条订阅。",
                            actionTitle: "新建订阅",
                            action: { showingCreateSheet = true }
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
                            .id(item.id)
                            .listRowBackground(
                                (selectedID == item.id || highlightedID == item.id)
                                    ? Color.accentColor.opacity(0.14)
                                    : Color(.secondarySystemGroupedBackground)
                            )
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    renewingSub = item.subscription
                                } label: {
                                    Label("续订", systemImage: "arrow.triangle.2.circlepath")
                                }
                                .tint(.green)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    toggleStatus(item.subscription)
                                } label: {
                                    Label(item.subscription.isActive ? "停用" : "启用",
                                          systemImage: item.subscription.isActive ? "pause.circle" : "play.circle")
                                }
                                .tint(item.subscription.isActive ? .orange : .blue)
                                Button {
                                    editingSubID = item.id
                                } label: {
                                    Label("编辑", systemImage: "pencil")
                                }
                                .tint(.accentColor)
                            }
                            .contextMenu {
                                Button {
                                    onSelect(item.subscription)
                                } label: {
                                    Label("查看详情", systemImage: "doc.text")
                                }
                                Button {
                                    renewingSub = item.subscription
                                } label: {
                                    Label("续订", systemImage: "arrow.triangle.2.circlepath")
                                }
                                Button {
                                    editingSubID = item.id
                                } label: {
                                    Label("编辑", systemImage: "pencil")
                                }
                                Button {
                                    cloneSource = item.subscription
                                } label: {
                                    Label("克隆", systemImage: "doc.on.doc")
                                }
                                Button {
                                    toggleStatus(item.subscription)
                                } label: {
                                    Label(item.subscription.isActive ? "停用" : "启用",
                                          systemImage: item.subscription.isActive ? "pause.circle" : "play.circle")
                                }
                                Divider()
                                Button(action: refresh) {
                                    Label("刷新列表", systemImage: "arrow.clockwise")
                                }
                            }
                            .accessibilityIdentifier("sub_row_\(item.id)")
                            .hoverEffect(.highlight)
                        }
                    } header: {
                        HStack {
                            Text(activeProfile?.name ?? "订阅列表")
                            Spacer()
                            if !currentSubtitle.isEmpty {
                                Text(currentSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("订阅")
            .navigationBarTitleDisplayMode(isEmbeddedInSplit ? .inline : .large)
            .searchable(
                text: $bootstrapStore.searchQuery,
                isPresented: $isSearchPresented,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: "搜索名称、分类、类型或备注"
            )
            .background(
                Button("") { isSearchPresented = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .hidden()
            )
            .refreshable {
                await bootstrapStore.invalidateAndRefresh(
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    nowProvider: nowProvider
                )
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingFilterSheet = true
                    } label: {
                        Label("筛选与排序", systemImage: bootstrapStore.filter.activeExtraCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityLabel("筛选与排序")
                    .accessibilityIdentifier("sub_filter_button")

                    Button {
                        showingCreateSheet = true
                    } label: {
                        Label("新建订阅", systemImage: "plus").labelStyle(.iconOnly)
                    }
                    .nativeAction(prominent: true)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("新建订阅")
                    .accessibilityIdentifier("sub_add_button")
                    .keyboardShortcut("n", modifiers: .command)

                    Menu {
                        Button(action: refresh) {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        if !isEmbeddedInSplit {
                            Button(action: onOpenServerPicker) {
                                Label("切换实例（\(activeProfile?.name ?? "未选择")）", systemImage: "server.rack")
                            }
                        }
                        if !hiddenTabs.isEmpty, let onOpenHiddenTab {
                            Divider()
                            ForEach(hiddenTabs, id: \.self) { tab in
                                Button { onOpenHiddenTab(tab) } label: {
                                    Label(tab.title, systemImage: tab.systemImage)
                                }
                            }
                        }
                    } label: {
                        Label("更多操作", systemImage: "ellipsis").labelStyle(.iconOnly)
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
            .sheet(isPresented: $showingCreateSheet) {
                SubscriptionEditor(
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    unknownWriteTracker: unknownWriteTracker,
                    now: nowProvider(),
                    onSaved: { saved in
                        handleSavedAndLocate(saved, message: "已创建「\(saved.name)」", proxy: proxy)
                    }
                )
            }
            .sheet(item: Binding(
                get: { cloneSource },
                set: { cloneSource = $0 }
            )) { src in
                SubscriptionEditor(
                    cloneFrom: src,
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    unknownWriteTracker: unknownWriteTracker,
                    now: nowProvider(),
                    onSaved: { saved in
                        handleSavedAndLocate(saved, message: "已克隆「\(saved.name)」", proxy: proxy)
                    }
                )
            }
            .sheet(item: Binding(
                get: { editingSubID.map { IdentifiedString(id: $0) } },
                set: { editingSubID = $0?.id }
            )) { wrapped in
                EditLoader(
                    subscriptionID: wrapped.id,
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    unknownWriteTracker: unknownWriteTracker,
                    nowProvider: nowProvider,
                    onSaved: { saved in
                        handleSavedAndLocate(saved, message: "已保存「\(saved.name)」", proxy: proxy)
                    }
                )
            }
            .sheet(item: $renewingSub) { sub in
                RenewSheet(
                    subscription: sub,
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    unknownWriteTracker: unknownWriteTracker,
                    nowProvider: nowProvider,
                    onRenewed: { updated in
                        handleSavedAndLocate(updated, message: "已续订「\(updated.name)」", proxy: proxy)
                    }
                )
            }
        }
    }

    private func refresh() {
        bootstrapStore.refresh(coordinator: coordinator, snapshotStore: snapshotStore, nowProvider: nowProvider)
    }

    private func handleSavedAndLocate(_ saved: Subscription, message: String, proxy: ScrollViewProxy) {
        actionError = nil
        actionFeedback = message
        highlightedID = saved.id
        onDataMutated?()
        if saved.isActive && bootstrapStore.filter.tab == .inactive {
            bootstrapStore.filter.tab = .allActive
        } else if !saved.isActive && bootstrapStore.filter.tab != .inactive {
            bootstrapStore.filter.tab = .inactive
        }
        Task {
            await bootstrapStore.invalidateAndRefresh(
                coordinator: coordinator,
                snapshotStore: snapshotStore,
                nowProvider: nowProvider
            )
            try? await Task.sleep(nanoseconds: 150_000_000)
            withAnimation {
                proxy.scrollTo(saved.id, anchor: .center)
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if actionFeedback == message {
                actionFeedback = nil
            }
            if highlightedID == saved.id {
                highlightedID = nil
            }
        }
    }

    private func toggleStatus(_ sub: Subscription) {
        actionError = nil
        let targetState = !sub.isActive
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                return
            }
            do {
                try await SubscriptionRepository(client: client).toggleStatus(id: sub.id, isActive: targetState)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                actionFeedback = targetState ? "已启用「\(sub.name)」" : "已停用「\(sub.name)」"
                onDataMutated?()
                await bootstrapStore.invalidateAndRefresh(
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    nowProvider: nowProvider
                )
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                actionError = error.localizedDescription
            }
        }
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
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? tint : Color(.secondarySystemGroupedBackground),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .contentShape(Capsule())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("quick_tab_\(tab.rawValue)")
        .hoverEffect(.highlight)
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

    private static let iconFamilies: [([String], String, Color)] = [
        (["影音", "视频", "流媒体", "娱乐", "video"], "play.fill", .purple),
        (["音乐", "music"], "music.note", .pink),
        (["云", "cloud", "存储", "服务器", "vps"], "icloud.fill", .blue),
        (["域名", "网络", "domain", "vpn"], "globe", .teal),
        (["阅读", "学习", "教育", "book"], "book.fill", .orange),
        (["工具", "开发", "软件", "人工智能"], "square.grid.2x2.fill", .indigo),
        (["社交", "通讯"], "message.fill", .green)
    ]

    private func serviceIcon(category: String, type: String) -> (symbol: String, color: Color) {
        let key = (category + " " + type).lowercased()
        if key.split(separator: " ").contains("ai") { return ("sparkles", .indigo) }
        for (terms, symbol, color) in Self.iconFamilies where terms.contains(where: { key.contains($0) }) {
            return (symbol, color)
        }
        return ("creditcard.fill", .gray)
    }

    private func subscriptionRow(_ item: SubscriptionListItem) -> some View {
        let sub = item.subscription
        let color = Appearance.statusColor(isActive: sub.isActive, daysLeft: item.daysLeft)
        let expiryText = sub.parsedExpiryDate.map { CalendarDay.formatYYYYMMDD($0, timezone: timezone) } ?? sub.expiryDate

        return HStack(spacing: 10) {
            let icon = serviceIcon(category: sub.category, type: sub.customType)
            SettingsGlyph(symbol: icon.symbol, color: sub.isActive ? icon.color : .gray, large: true)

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
                    .font(.caption)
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
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text("未定价")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text(Appearance.statusLabel(isActive: sub.isActive, daysLeft: item.daysLeft))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .layoutPriority(1)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct IdentifiedString: Identifiable {
    let id: String
}
