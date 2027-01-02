import SwiftUI
import SubsTrackerCore

struct SubscriptionList: View {
    @EnvironmentObject private var iconStore: SubscriptionIconStore
    @Environment(\.isAppLocked) private var isAppLocked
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
    var onDeletedSubscription: ((String) -> Void)? = nil

    @State private var showingFilterSheet = false
    @State private var showingCreateSheet = false
    @State private var isSearchPresented = false
    @State private var editingSubID: String?
    @State private var cloneSource: Subscription?
    @State private var renewingSub: Subscription?
    @State private var highlightedID: String?
    @State private var actionFeedback: String?
    @State private var actionError: String?
    @State private var activeIconConflict: IconConflictRecord?
    @State private var isFlushingIcons = false
    @State private var pendingDelete: DeleteTargetSnapshot?
    @State private var pendingVerifyDelete: DeleteTargetSnapshot?
    @State private var pendingExpiredOnceActivate: Subscription?
    @State private var isDeleting = false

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
            listBody(snap: snap, items: items, proxy: proxy)
        }
    }

    @ViewBuilder
    private func bannerSections() -> some View {
        if let actionFeedback {
            Section {
                StatusBanner(icon: "checkmark.circle.fill", text: actionFeedback, tint: .green)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            }
        }
        if let actionError {
            Section {
                StatusBanner(
                    icon: "exclamationmark.triangle.fill",
                    text: actionError,
                    tint: .red,
                    actionTitle: pendingVerifyDelete != nil ? "核对状态" : nil,
                    action: pendingVerifyDelete != nil ? { verifyPendingDelete() } : nil
                )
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
        iconSyncBanner()
    }

    @ViewBuilder
    private func iconSyncBanner() -> some View {
        if let serverID = stamp?.serverID {
            let iconConflicts = iconStore.conflictRecords(serverID: serverID)
            let iconPending = iconStore.pendingMutations(serverID: serverID)
            if let firstConflict = iconConflicts.first {
                Section {
                    StatusBanner(
                        icon: "exclamationmark.triangle.fill",
                        text: "有 \(iconConflicts.count) 个订阅图标存在版本冲突",
                        tint: .orange,
                        actionTitle: "处理冲突",
                        action: { activeIconConflict = firstConflict }
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            } else if !iconPending.isEmpty {
                Section {
                    StatusBanner(
                        icon: "icloud.and.arrow.up",
                        text: "有 \(iconPending.count) 个订阅图标等待同步",
                        tint: .blue,
                        actionTitle: isFlushingIcons ? "同步中…" : "立即同步",
                        action: flushPendingIcons
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }
        }
    }

    @ViewBuilder
    private func listBody(snap: SubscriptionListSnapshot, items: [SubscriptionListItem], proxy: ScrollViewProxy) -> some View {
        let baseList = List {
            bannerSections()

            Section {
                quickFilters(snap)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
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

            listContentSections(items: items)
        }
        let configuredList = baseList
            .listStyle(.insetGrouped)
            .contentMargins(.top, isEmbeddedInSplit ? 8 : nil, for: .scrollContent)
            .listSectionSpacing(isEmbeddedInSplit ? 12 : 20)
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
            .toolbar { listToolbar() }

        let sheetedList = attachListSheets(to: configuredList, snap: snap, proxy: proxy)
        attachListAlerts(to: sheetedList)
    }

    private func attachListSheets<Content: View>(
        to content: Content,
        snap: SubscriptionListSnapshot,
        proxy: ScrollViewProxy
    ) -> some View {
        content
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

    private func attachListAlerts<Content: View>(to content: Content) -> some View {
        content
            .alert(
                "确定删除此订阅？",
                isPresented: Binding(
                    get: { pendingDelete != nil && !isAppLocked },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                presenting: pendingDelete
            ) { target in
                Button("确定删除", role: .destructive) {
                    pendingDelete = nil
                    executeDelete(target)
                }
                Button("取消", role: .cancel) {
                    pendingDelete = nil
                }
            } message: { target in
                Text(target.message)
            }
            .alert(
                "启用已过期的一次性订阅？",
                isPresented: Binding(
                    get: { pendingExpiredOnceActivate != nil },
                    set: { if !$0 { pendingExpiredOnceActivate = nil } }
                ),
                presenting: pendingExpiredOnceActivate
            ) { target in
                Button("确认启用", role: .destructive) {
                    pendingExpiredOnceActivate = nil
                    executeToggleStatus(target, targetState: true, deleteConfirmed: true)
                }
                .accessibilityIdentifier("list_confirm_expired_once_activate_button")
                Button("取消", role: .cancel) {
                    pendingExpiredOnceActivate = nil
                }
            } message: { _ in
                Text("该一次性订阅已过期，启用后可能立即移入回收站（7 天内可恢复），是否继续？")
            }
            .alert(
                "图标版本冲突",
                isPresented: Binding(
                    get: { activeIconConflict != nil },
                    set: { if !$0 { activeIconConflict = nil } }
                ),
                presenting: activeIconConflict
            ) { conflict in
                Button("采用服务器版本", role: .cancel) {
                    if let serverID = stamp?.serverID {
                        iconStore.resolveConflictAcceptServer(serverID: serverID, subscriptionID: conflict.subscriptionID)
                        actionFeedback = "已采用服务器图标版本"
                    }
                    activeIconConflict = nil
                }
                Button("保留本机覆盖", role: .destructive) {
                    activeIconConflict = nil
                    guard let stamp else { return }
                    Task {
                        do {
                            _ = try await iconStore.resolveConflictOverwrite(
                                serverID: stamp.serverID,
                                subscriptionID: conflict.subscriptionID,
                                stamp: stamp,
                                coordinator: coordinator
                            )
                            actionFeedback = "已用本机图标覆盖服务器"
                            refresh()
                        } catch {
                            actionError = error.localizedDescription
                        }
                    }
                }
            } message: { conflict in
                Text(conflict.message)
            }
            .onChange(of: stamp) { _, next in
                if let pending = pendingDelete, pending.stamp != next {
                    pendingDelete = nil
                }
                pendingVerifyDelete = nil
            }
            .onChange(of: isAppLocked) { _, locked in
                if locked {
                    pendingDelete = nil
                }
            }
    }

    @ViewBuilder
    private func listContentSections(items: [SubscriptionListItem]) -> some View {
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
                    rowButton(item)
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

    private func rowButton(_ item: SubscriptionListItem) -> some View {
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
            if item.subscription.canRenew {
                Button {
                    renewingSub = item.subscription
                } label: {
                    Label("续订", systemImage: "arrow.triangle.2.circlepath")
                }
                .tint(.green)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                requestDelete(item.subscription)
            } label: {
                Label("删除", systemImage: "trash")
            }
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
            if item.subscription.canRenew {
                Button {
                    renewingSub = item.subscription
                } label: {
                    Label("续订", systemImage: "arrow.triangle.2.circlepath")
                }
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
            Divider()
            Button(role: .destructive) {
                requestDelete(item.subscription)
            } label: {
                Label("删除订阅", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("sub_row_\(item.id)")
        .hoverEffect(.highlight)
    }

    @ToolbarContentBuilder
    private func listToolbar() -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                showingFilterSheet = true
            } label: {
                Label("筛选与排序", systemImage: bootstrapStore.filter.activeExtraCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    .labelStyle(.iconOnly)
            }
            .tint(bootstrapStore.filter.activeExtraCount > 0 ? Color.accentColor : Color.primary)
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
            .tint(.primary)
            .accessibilityLabel("更多操作")
            .accessibilityIdentifier("sub_more_button")
        }
    }

    private func requestDelete(_ sub: Subscription) {
        guard !isAppLocked, let stamp else { return }
        let target = DeleteTargetSnapshot.capture(
            subscription: sub,
            allSubscriptions: effectiveData?.subscriptions ?? [],
            stamp: stamp,
            serverName: activeProfile?.name ?? "当前实例",
            timezone: timezone
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if !isAppLocked {
                pendingDelete = target
            }
        }
    }

    private func executeDelete(_ target: DeleteTargetSnapshot) {
        guard !isDeleting else { return }
        isDeleting = true
        actionError = nil
        pendingVerifyDelete = nil
        Task {
            let outcome = await SubscriptionDeleteCoordinator.execute(
                target: target,
                coordinator: coordinator,
                iconStore: iconStore,
                bootstrapStore: bootstrapStore,
                snapshotStore: snapshotStore,
                nowProvider: nowProvider,
                isLocked: isAppLocked,
                onDeleted: { deletedID in
                    onDeletedSubscription?(deletedID)
                    onDataMutated?()
                },
                onSyncDeviceReminders: nil
            )
            isDeleting = false
            switch outcome {
            case .deleted(let msg, let refreshFailed):
                if refreshFailed {
                    actionError = msg
                } else {
                    actionFeedback = msg
                }
            case .ambiguous(let msg):
                pendingVerifyDelete = target
                actionError = msg
            case .rejected(let msg):
                actionError = msg
            case .ignoredStaleOrInFlight:
                break
            }
        }
    }

    private func verifyPendingDelete() {
        guard let target = pendingVerifyDelete else { return }
        Task {
            let result = await SubscriptionDeleteCoordinator.verifyOutcome(
                target: target,
                coordinator: coordinator,
                iconStore: iconStore,
                bootstrapStore: bootstrapStore,
                snapshotStore: snapshotStore,
                nowProvider: nowProvider,
                onConfirmedAbsent: { deletedID in
                    onDeletedSubscription?(deletedID)
                    onDataMutated?()
                }
            )
            switch result {
            case .confirmedAbsent(let msg):
                pendingVerifyDelete = nil
                actionError = nil
                actionFeedback = msg
            case .stillExists(let msg):
                pendingVerifyDelete = nil
                actionError = msg
            case .unauthorized(let msg):
                pendingVerifyDelete = nil
                actionError = msg
            case .networkFailed(let msg):
                actionError = msg
            case .ignoredStale:
                break
            }
        }
    }

    private func flushPendingIcons() {
        guard !isFlushingIcons, let stamp else { return }
        isFlushingIcons = true
        Task {
            defer { isFlushingIcons = false }
            let summary = await iconStore.flushPending(
                stamp: stamp,
                coordinator: coordinator,
                supportsRemote: effectiveData?.supportsSubscriptionIcons == true
            )
            guard !summary.skipped else { return }
            if summary.conflicts > 0 {
                actionError = "图标同步发现 \(summary.conflicts) 项冲突，请处理"
            } else if summary.failed > 0 {
                actionError = "图标同步部分失败：\(summary.applied) 成功，\(summary.failed) 待重试"
            } else if summary.applied > 0 {
                actionFeedback = "已同步 \(summary.applied) 个订阅图标"
                refresh()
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
        if SubscriptionDraft.needsExpiredOnceReactivationConfirm(
            subscription: sub,
            nextActive: targetState,
            timezone: timezone,
            now: nowProvider()
        ) {
            pendingExpiredOnceActivate = sub
            return
        }
        executeToggleStatus(sub, targetState: targetState, deleteConfirmed: false)
    }

    private func executeToggleStatus(_ sub: Subscription, targetState: Bool, deleteConfirmed: Bool) {
        actionError = nil
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                return
            }
            do {
                try await SubscriptionRepository(client: client).toggleStatus(
                    id: sub.id,
                    isActive: targetState,
                    deleteConfirmed: deleteConfirmed
                )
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

    private func quickFilters(_ snap: SubscriptionListSnapshot) -> some View {
        let active = quickFilterButton(tab: .allActive, count: snap.activeCount, tint: .accentColor)
        let soon = quickFilterButton(tab: .dueSoon, count: snap.dueSoonCount, tint: .orange)
        let overdue = quickFilterButton(tab: .overdue, count: snap.overdueCount, tint: .red)
        let inactive = quickFilterButton(tab: .inactive, count: snap.inactiveCount, tint: .secondary)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { active; soon; overdue; inactive }
                .fixedSize(horizontal: true, vertical: false)
            Grid(horizontalSpacing: 8, verticalSpacing: 4) {
                GridRow { active; soon }
                GridRow { overdue; inactive }
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(spacing: 4) { active; soon; overdue; inactive }
        }
        .frame(maxWidth: .infinity)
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
            .padding(.horizontal, 8)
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
        if let mode = bootstrapStore.filter.mode { parts.append("模式：\(SubscriptionMode.parse(mode).label)") }
        if bootstrapStore.filter.sortOrder == .nameAsc { parts.append("按名称") }
        if bootstrapStore.filter.sortOrder == .amountDesc { parts.append("按金额") }
        parts.append("共 \(count) 项")
        return parts.joined(separator: " · ")
    }

    private func subscriptionRow(_ item: SubscriptionListItem) -> some View {
        let sub = item.subscription
        let color: Color = sub.isLifetime ? .green : Appearance.statusColor(isActive: sub.isActive, daysLeft: item.daysLeft)
        let expiryText: String = {
            if sub.isLifetime {
                if let s = sub.startDate, !s.isEmpty { return "购于 \(String(s.prefix(10)))" }
                return "永久买断"
            }
            return sub.parsedExpiryDate.map { CalendarDay.formatYYYYMMDD($0, timezone: timezone) } ?? sub.expiryDate
        }()

        return HStack(spacing: 10) {
            SubscriptionIconView(subscription: sub, serverID: stamp?.serverID)

            VStack(alignment: .leading, spacing: 3) {
                Text(sub.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(isEmbeddedInSplit ? 2 : 1)
                HStack(spacing: 6) {
                    if !sub.category.isEmpty {
                        Text(sub.category)
                    }
                    Text(sub.periodLabel)
                    if sub.useLunar && !sub.isLifetime && !sub.isOnce {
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
                Text(sub.isLifetime ? "永久有效" : Appearance.statusLabel(isActive: sub.isActive, daysLeft: item.daysLeft))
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
