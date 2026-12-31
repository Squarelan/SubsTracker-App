import SwiftUI
import SubsTrackerCore

struct SubscriptionDetail: View {
    @EnvironmentObject private var iconStore: SubscriptionIconStore
    let subscriptionID: String
    let fallback: Subscription?
    let timezone: String
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let bootstrapStore: BootstrapStore
    let snapshotStore: SnapshotStore
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let nowProvider: @Sendable () -> Date
    var onReturnToList: (() -> Void)? = nil
    var onDeleted: (() -> Void)? = nil
    var onCloned: ((Subscription) -> Void)? = nil
    var onSyncDeviceReminders: (() async -> ReconcileSummary?)? = nil
    var isHiddenByFilter: Bool = false
    var onClearFilter: (() -> Void)? = nil

    @StateObject private var store = SubscriptionStore()
    @State private var showingEditSheet = false
    @State private var showingCloneSheet = false
    @State private var showingRenewSheet = false
    @State private var showingRuleEditor = false
    @State private var showingIconPicker = false
    @State private var editingPayment: PaymentRecord?
    @State private var confirmDelete = false
    @State private var isMutating = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false
    @State private var canRetryReconcileOnly = false
    @State private var isRetryingReconcile = false

    private var activeSub: Subscription? {
        store.subscription ?? fallback
    }

    var body: some View {
        Group {
            if store.isNotFound {
                EmptyStateView(
                    systemImage: "questionmark.folder",
                    title: "订阅不存在",
                    description: "该条目可能已被删除或不属于当前实例。",
                    actionTitle: onReturnToList != nil ? "返回列表" : "重新加载",
                    action: {
                        if let onReturnToList {
                            onReturnToList()
                        } else {
                            reload()
                        }
                    }
                )
            } else if let sub = activeSub {
                detailForm(sub)
            } else if store.isLoadingDetail {
                ProgressView("正在加载订阅详情…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = store.errorMessage {
                EmptyStateView(
                    systemImage: "wifi.exclamationmark",
                    title: "加载详情失败",
                    description: err,
                    actionTitle: "重试",
                    action: reload
                )
            } else {
                EmptyStateView(
                    systemImage: "doc.text.magnifyingglass",
                    title: "选择一项订阅",
                    description: "从左侧列表查看到期日、金额、提醒规则与付款记录。"
                )
            }
        }
        .navigationTitle(activeSub?.name ?? "订阅详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let sub = activeSub {
                    Button {
                        showingEditSheet = true
                    } label: {
                        Label("编辑", systemImage: "square.and.pencil").labelStyle(.iconOnly)
                    }
                    .tint(.primary)
                    .disabled(isMutating)
                    .accessibilityIdentifier("detail_edit_button")

                    Menu {
                        Button(action: reload) {
                            Label("刷新详情", systemImage: "arrow.clockwise")
                        }
                        Button {
                            showingCloneSheet = true
                        } label: {
                            Label("克隆订阅", systemImage: "doc.on.doc")
                        }
                        Button {
                            toggleStatus(sub)
                        } label: {
                            Label(sub.isActive ? "停用订阅" : "启用订阅",
                                  systemImage: sub.isActive ? "pause.circle" : "play.circle")
                        }
                        Button {
                            sendTestNotify(sub)
                        } label: {
                            Label("发送测试通知", systemImage: "bell.badge")
                        }
                        Divider()
                        Button(role: .destructive) {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                confirmDelete = true
                            }
                        } label: {
                            Label("删除订阅", systemImage: "trash")
                        }
                    } label: {
                        Label("更多操作", systemImage: "ellipsis").labelStyle(.iconOnly)
                    }
                    .disabled(isMutating)
                    .tint(.primary)
                    .accessibilityLabel("更多操作")
                    .accessibilityIdentifier("detail_more_button")
                } else {
                    Button(action: reload) {
                        Label("刷新", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .accessibilityLabel("刷新详情")
                    .accessibilityIdentifier("detail_refresh_button")
                }
            }
        }
        .task(id: "\(stamp?.serverID ?? ""):\(stamp?.epoch ?? 0):\(subscriptionID)") {
            reload()
        }
        .sheet(isPresented: $showingEditSheet) {
            EditLoader(
                subscriptionID: subscriptionID,
                timezone: timezone,
                stamp: stamp,
                coordinator: coordinator,
                bootstrapStore: bootstrapStore,
                unknownWriteTracker: unknownWriteTracker,
                nowProvider: nowProvider,
                onSaved: { saved in
                    showFeedback("已保存「\(saved.name)」", isError: false)
                    Task {
                        await refreshAfterMutation()
                    }
                }
            )
        }
        .sheet(isPresented: $showingCloneSheet) {
            if let sub = activeSub {
                SubscriptionEditor(
                    cloneFrom: sub,
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    unknownWriteTracker: unknownWriteTracker,
                    now: nowProvider(),
                    onSaved: { saved in
                        showFeedback("已克隆「\(saved.name)」", isError: false)
                        Task {
                            await bootstrapStore.invalidateAndRefresh(
                                coordinator: coordinator,
                                snapshotStore: snapshotStore,
                                nowProvider: nowProvider
                            )
                            onCloned?(saved)
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingRenewSheet) {
            if let sub = activeSub {
                RenewSheet(
                    subscription: sub,
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    unknownWriteTracker: unknownWriteTracker,
                    nowProvider: nowProvider,
                    onRenewed: { updated in
                        showFeedback("已续订「\(updated.name)」", isError: false)
                        Task {
                            await refreshAfterMutation()
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingRuleEditor) {
            if let sub = activeSub {
                RuleEditor(
                    subscriptionID: subscriptionID,
                    initialRules: store.rules ?? sub.reminderRules,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    onSaved: { _ in
                        Task {
                            await refreshAfterMutationAndReconcile(message: "提醒规则已保存")
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingIconPicker) {
            if let sub = activeSub {
                SubscriptionIconPicker(
                    choice: SubscriptionIcon(preference: sub.iconState?.icon ?? .auto()),
                    automatic: .automatic(sub.name, sub.customType, sub.category),
                    matchFields: [sub.name, sub.customType, sub.category],
                    initialPreference: sub.iconState?.icon,
                    apply: { chosen in
                        if let stamp, !(bootstrapStore.data?.supportsSubscriptionIcons ?? false) {
                            chosen.save(stamp.serverID, sub.id)
                        }
                    },
                    onSavePreference: { pref, overrideRev in
                        await saveIconStandalone(sub: sub, preference: pref, overrideRevision: overrideRev)
                    }
                )
            }
        }
        .sheet(item: $editingPayment) { payment in
            PaymentEditor(
                subscriptionID: subscriptionID,
                subscriptionName: activeSub?.name,
                payment: payment,
                timezone: timezone,
                stamp: stamp,
                coordinator: coordinator,
                onChanged: {
                    showFeedback("付款记录已更新", isError: false)
                    Task {
                        await refreshAfterMutation()
                    }
                }
            )
        }
        .alert(
            "删除订阅",
            isPresented: $confirmDelete
        ) {
            if let sub = activeSub {
                Button("删除「\(sub.name)」", role: .destructive) {
                    deleteSubscription(sub)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后将从服务端移除此订阅及其付款记录，无法撤销。")
        }
    }

    private func reload() {
        store.load(id: subscriptionID, fallback: fallback, stamp: stamp, coordinator: coordinator)
    }

    private func refreshAfterMutation() async {
        reload()
        await bootstrapStore.invalidateAndRefresh(
            coordinator: coordinator,
            snapshotStore: snapshotStore,
            nowProvider: nowProvider
        )
        if let onSyncDeviceReminders {
            _ = await onSyncDeviceReminders()
        }
    }

    private func refreshAfterMutationAndReconcile(message: String) async {
        reload()
        await bootstrapStore.invalidateAndRefresh(
            coordinator: coordinator,
            snapshotStore: snapshotStore,
            nowProvider: nowProvider
        )
        if let onSyncDeviceReminders, let summary = await onSyncDeviceReminders() {
            if summary.isPartialFailure {
                showFeedback("\(message)（\(summary.statusDescription)）", isError: true, allowRetryReconcileOnly: true)
            } else {
                showFeedback("\(message) · \(summary.statusDescription)", isError: false, allowRetryReconcileOnly: false)
            }
        } else {
            showFeedback(message, isError: false, allowRetryReconcileOnly: false)
        }
    }

    private func retryLocalReconcileOnly() {
        guard !isRetryingReconcile, let onSyncDeviceReminders else { return }
        isRetryingReconcile = true
        Task {
            defer { isRetryingReconcile = false }
            if let summary = await onSyncDeviceReminders() {
                if summary.isPartialFailure {
                    showFeedback("提醒规则已保存，本机重排仍失败（\(summary.statusDescription)）", isError: true, allowRetryReconcileOnly: true)
                } else {
                    showFeedback("本机提醒已重新排程 · \(summary.statusDescription)", isError: false, allowRetryReconcileOnly: false)
                }
            } else {
                showFeedback("当前无法执行本机提醒重排", isError: true, allowRetryReconcileOnly: true)
            }
        }
    }

    private func showFeedback(_ text: String, isError: Bool, allowRetryReconcileOnly: Bool = false) {
        feedbackMessage = text
        feedbackIsError = isError
        canRetryReconcileOnly = allowRetryReconcileOnly
    }

    private func pendingLegacyMigration(for sub: Subscription) -> LegacyMigrationResult? {
        guard let stamp,
              bootstrapStore.data?.supportsSubscriptionIcons == true,
              (sub.iconState?.revision ?? 0) == 0,
              let legacy = SubscriptionIcon.loadLegacyRecord(stamp.serverID, sub.id) else {
            return nil
        }
        return LegacySubscriptionIconMigrator.convert(legacy, remoteState: sub.iconState)
    }

    private func saveIconStandalone(
        sub: Subscription,
        preference: SubscriptionIconPreference,
        overrideRevision: Int?
    ) async -> IconSaveOutcome {
        guard let stamp else {
            return .failed("当前会话已失效")
        }
        guard bootstrapStore.data?.supportsSubscriptionIcons == true else {
            SubscriptionIcon(preference: preference).save(stamp.serverID, sub.id)
            return .saved(SubscriptionIconState(revision: 0, icon: preference))
        }
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            return .failed("当前会话已失效，请重新登录")
        }
        let expectedRev = overrideRevision ?? sub.iconState?.revision ?? 0
        do {
            let saved = try await SubscriptionRepository(client: client).putIcon(
                subID: sub.id,
                expectedRevision: expectedRev,
                mutationID: UUID().uuidString.lowercased(),
                icon: preference
            )
            guard await coordinator.isCurrent(stamp: stamp) else {
                return .failed("实例已切换")
            }
            SubscriptionIcon().save(stamp.serverID, sub.id)
            iconStore.saveConfirmed(serverID: stamp.serverID, subscriptionID: sub.id, state: saved)
            showFeedback("图标已同步", isError: false)
            await refreshAfterMutation()
            return .saved(saved)
        } catch let conflict as IconConflictError {
            iconStore.recordConflict(
                serverID: stamp.serverID,
                record: IconConflictRecord(
                    subscriptionID: sub.id,
                    localIcon: preference,
                    localMutationID: UUID().uuidString.lowercased(),
                    localExpectedRevision: expectedRev,
                    serverState: conflict.serverState,
                    message: conflict.message
                )
            )
            return .conflict(conflict.serverState, message: conflict.message)
        } catch {
            iconStore.queuePending(
                serverID: stamp.serverID,
                subscriptionID: sub.id,
                expectedRevision: expectedRev,
                icon: preference
            )
            return .failed("图标暂未上传，已加入待同步队列：\(error.localizedDescription)")
        }
    }

    private func toggleStatus(_ sub: Subscription) {
        guard !isMutating else { return }
        isMutating = true
        let next = !sub.isActive
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isMutating = false
                return
            }
            do {
                try await SubscriptionRepository(client: client).toggleStatus(id: sub.id, isActive: next)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                showFeedback(next ? "已启用「\(sub.name)」" : "已停用「\(sub.name)」", isError: false)
                await refreshAfterMutation()
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                showFeedback(error.localizedDescription, isError: true)
            }
            isMutating = false
        }
    }

    private func sendTestNotify(_ sub: Subscription) {
        guard !isMutating else { return }
        isMutating = true
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isMutating = false
                return
            }
            do {
                let msg = try await SubscriptionRepository(client: client).testNotify(id: sub.id)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                showFeedback(msg, isError: false)
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                showFeedback(error.localizedDescription, isError: true)
            }
            isMutating = false
        }
    }

    private func deleteSubscription(_ sub: Subscription) {
        guard !isMutating else { return }
        isMutating = true
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isMutating = false
                return
            }
            do {
                try await SubscriptionRepository(client: client).delete(id: sub.id)
                SubscriptionIcon().save(stamp.serverID, sub.id)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                await bootstrapStore.invalidateAndRefresh(
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    nowProvider: nowProvider
                )
                isMutating = false
                if let onDeleted {
                    onDeleted()
                } else {
                    onReturnToList?()
                }
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                showFeedback(error.localizedDescription, isError: true)
                isMutating = false
            }
        }
    }

    @ViewBuilder
    private func detailForm(_ sub: Subscription) -> some View {
        let daysLeft = sub.parsedExpiryDate.map {
            CalendarDay.daysBetween(from: nowProvider(), to: $0, timezone: timezone)
        }
        let expiryDisplay = sub.parsedExpiryDate.map {
            CalendarDay.formatYYYYMMDD($0, timezone: timezone)
        } ?? sub.expiryDate

        List {
            if let feedbackMessage {
                Section {
                    StatusBanner(
                        icon: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                        text: feedbackMessage,
                        tint: feedbackIsError ? .red : .green,
                        actionTitle: canRetryReconcileOnly ? (isRetryingReconcile ? "排程中…" : "仅重新排程") : nil,
                        action: canRetryReconcileOnly ? retryLocalReconcileOnly : nil
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .accessibilityIdentifier(canRetryReconcileOnly ? "detail_retry_reconcile_only_banner" : "detail_feedback_banner")
                }
            }

            if isHiddenByFilter {
                Section {
                    StatusBanner(
                        icon: "line.3.horizontal.decrease.circle",
                        text: "当前筛选条件已隐藏「\(sub.name)」，左侧列表暂不显示此项。",
                        tint: .orange,
                        actionTitle: onClearFilter != nil ? "清除筛选" : nil,
                        action: onClearFilter
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .accessibilityIdentifier("detail_hidden_by_filter_banner")
                }
            }

            if let err = store.errorMessage {
                Section {
                    StatusBanner(
                        icon: "wifi.slash",
                        text: "详情刷新失败，当前显示缓存：\(err)",
                        tint: .orange,
                        actionTitle: "重试",
                        action: reload
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            if let sub = activeSub, let migration = pendingLegacyMigration(for: sub) {
                Section {
                    StatusBanner(
                        icon: "arrow.triangle.2.circlepath.circle",
                        text: migration.unmappedSFSymbol != nil
                            ? "检测到本机旧图标（未映射符号 \(migration.unmappedSFSymbol!) 已保留配色），是否上传同步？"
                            : "检测到本机旧图标偏好，是否上传同步至服务端？",
                        tint: .blue,
                        actionTitle: "上传同步",
                        action: {
                            Task {
                                _ = await saveIconStandalone(
                                    sub: sub,
                                    preference: migration.preference,
                                    overrideRevision: 0
                                )
                            }
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Button {
                                showingIconPicker = true
                            } label: {
                                SubscriptionIconView(subscription: sub, serverID: stamp?.serverID)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("更换图标")
                            .accessibilityIdentifier("detail_icon_button")
                            Text(sub.name)
                                .font(.headline)
                                .accessibilityIdentifier("detail_sub_name")
                        }
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(Appearance.statusLabel(isActive: sub.isActive, daysLeft: daysLeft))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Appearance.statusColor(isActive: sub.isActive, daysLeft: daysLeft))
                                Text(expiryDisplay)
                                    .font(.title3.weight(.semibold))
                                    .monospacedDigit()
                                if sub.useLunar {
                                    Label("农历周期", systemImage: "moon.stars")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if sub.amount != nil {
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(CurrencyFormat.format(sub.amount, currency: sub.currency))
                                        .font(.title2.weight(.bold))
                                        .monospacedDigit()
                                    Text("\(sub.currency) · \(sub.periodLabel)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("未定价")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button {
                        showingRenewSheet = true
                    } label: {
                        Text("立即续订")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 30, alignment: .center)
                    }
                    .nativeAction(prominent: true)
                    .controlSize(.large)
                    .disabled(isMutating)
                    .accessibilityIdentifier("detail_renew_button")
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("detail_pane_\(sub.id)")
            }

            Section("基本信息") {
                detailRow(label: "分类", value: sub.category.isEmpty ? "未分类" : sub.category)
                if !sub.customType.isEmpty {
                    detailRow(label: "类型", value: sub.customType)
                }
                detailRow(label: "周期模式", value: sub.subscriptionMode == "reset" ? "到期重置" : "循环订阅")
                detailRow(label: "自动续订", value: sub.autoRenew ? "已开启" : "已关闭")
                detailRow(label: "状态", value: sub.isActive ? "活跃" : "已停用")
                if let startDate = sub.startDate, !startDate.isEmpty {
                    detailRow(label: "开始日期", value: CalendarDay.displayDate(startDate, timezone: timezone), monospaced: true)
                }
                if !sub.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("备注")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(sub.notes)
                            .font(.body)
                    }
                    .padding(.vertical, 2)
                }
            }

            RuleActionsSection(
                subscriptionID: subscriptionID,
                rules: store.rules ?? sub.reminderRules,
                isLoading: store.isLoadingRules && store.rules == nil,
                errorMessage: store.rulesErrorMessage,
                stamp: stamp,
                coordinator: coordinator,
                onManageRules: {
                    showingRuleEditor = true
                },
                onRetryLoad: reload,
                onRulesMutated: { message in
                    await refreshAfterMutationAndReconcile(message: message)
                },
                onFeedback: { text, isErr in
                    showFeedback(text, isError: isErr)
                }
            )

            Section("付款记录") {
                if sub.paymentHistory.isEmpty {
                    Text("暂无付款记录")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sub.paymentHistory) { payment in
                        Button {
                            editingPayment = payment
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(CalendarDay.displayDate(payment.date, timezone: timezone, includeTime: true))
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                        .monospacedDigit()
                                    if !payment.note.isEmpty {
                                        Text(payment.note)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(CurrencyFormat.format(payment.amount, currency: payment.currency))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("payment_row_\(payment.id)")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            reload()
        }
    }

    private func detailRow(label: String, value: String, monospaced: Bool = false) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(monospaced ? .body.monospacedDigit() : .body)
                .foregroundStyle(.primary)
        }
    }
}
