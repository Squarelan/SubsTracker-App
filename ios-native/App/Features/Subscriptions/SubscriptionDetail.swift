import SwiftUI
import SubsTrackerCore

private struct AppLockedEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var isAppLocked: Bool {
        get { self[AppLockedEnvironmentKey.self] }
        set { self[AppLockedEnvironmentKey.self] = newValue }
    }
}

struct DeleteTargetSnapshot: Identifiable, Equatable, Sendable {
    var id: String { guardKey }
    let stamp: SessionStamp
    let serverName: String
    let subscriptionID: String
    let subscriptionName: String
    let expiryDisplay: String
    let hasDuplicateName: Bool

    var serverID: String { stamp.serverID }
    var guardKey: String { "\(stamp.serverID)::\(subscriptionID)" }
    var shortID: String { String(subscriptionID.prefix(6)) }

    var message: String {
        let base = "将从『\(serverName)』删除『\(subscriptionName)』及其关联付款记录，并清理提醒规则。此操作无法撤销。"
        if hasDuplicateName {
            return "\(base)\n到期日：\(expiryDisplay) · ID：\(shortID)"
        }
        return base
    }

    static func capture(
        subscription: Subscription,
        allSubscriptions: [Subscription],
        stamp: SessionStamp,
        serverName: String,
        timezone: String
    ) -> DeleteTargetSnapshot {
        let trimmedName = subscription.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let dupCount = allSubscriptions.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedName
        }.count
        let expiryDisplay = subscription.parsedExpiryDate.map {
            CalendarDay.formatYYYYMMDD($0, timezone: timezone)
        } ?? (subscription.expiryDate.isEmpty ? "无日期" : subscription.expiryDate)
        return DeleteTargetSnapshot(
            stamp: stamp,
            serverName: serverName.isEmpty ? "当前实例" : serverName,
            subscriptionID: subscription.id,
            subscriptionName: subscription.name,
            expiryDisplay: expiryDisplay,
            hasDuplicateName: dupCount > 1
        )
    }
}

enum SubscriptionDeleteOutcome: Equatable, Sendable {
    case deleted(message: String, refreshFailed: Bool)
    case ambiguous(message: String)
    case rejected(message: String)
    case ignoredStaleOrInFlight
}

enum DeleteVerifyOutcome: Equatable, Sendable {
    case confirmedAbsent(message: String)
    case stillExists(message: String)
    case unauthorized(message: String)
    case networkFailed(message: String)
    case ignoredStale
}

@MainActor
enum SubscriptionDeleteCoordinator {
    private static var inFlight: Set<String> = []

    static func execute(
        target: DeleteTargetSnapshot,
        coordinator: SessionCoordinator,
        iconStore: SubscriptionIconStore,
        bootstrapStore: BootstrapStore,
        snapshotStore: SnapshotStore,
        nowProvider: @escaping @Sendable () -> Date,
        isLocked: Bool,
        onDeleted: ((String) -> Void)?,
        onSyncDeviceReminders: (() async -> ReconcileSummary?)?
    ) async -> SubscriptionDeleteOutcome {
        guard !isLocked, !inFlight.contains(target.guardKey) else {
            return .ignoredStaleOrInFlight
        }
        guard await coordinator.isCurrent(stamp: target.stamp),
              let client = await coordinator.currentClient() else {
            return .ignoredStaleOrInFlight
        }
        inFlight.insert(target.guardKey)
        defer { inFlight.remove(target.guardKey) }

        do {
            try await SubscriptionRepository(client: client).delete(id: target.subscriptionID)
            SubscriptionIcon().save(target.serverID, target.subscriptionID)
            iconStore.removeSubscription(serverID: target.serverID, subscriptionID: target.subscriptionID)

            guard await coordinator.isCurrent(stamp: target.stamp) else {
                return .ignoredStaleOrInFlight
            }

            onDeleted?(target.subscriptionID)
            await bootstrapStore.invalidateAndRefresh(
                coordinator: coordinator,
                snapshotStore: snapshotStore,
                nowProvider: nowProvider
            )
            let refreshFailed = bootstrapStore.offlineError != nil
            if let onSyncDeviceReminders {
                _ = await onSyncDeviceReminders()
            }
            let message = refreshFailed
                ? "已删除『\(target.subscriptionName)』，但刷新列表失败，请稍后重试"
                : "已删除『\(target.subscriptionName)』"
            return .deleted(message: message, refreshFailed: refreshFailed)
        } catch let apiError as APIError {
            guard await coordinator.isCurrent(stamp: target.stamp) else {
                return .ignoredStaleOrInFlight
            }
            if apiError.isNetworkOrTimeout {
                return .ambiguous(message: "删除结果待确认，请刷新核对")
            }
            // Do not blindly treat HTTP 400 "订阅不存在" as silent success.
            return .rejected(message: "删除失败：\(apiError.localizedDescription)")
        } catch {
            guard await coordinator.isCurrent(stamp: target.stamp) else {
                return .ignoredStaleOrInFlight
            }
            if isLikelyNetworkError(error) {
                return .ambiguous(message: "删除结果待确认，请刷新核对")
            }
            return .rejected(message: "删除失败：\(error.localizedDescription)")
        }
    }

    static func verifyOutcome(
        target: DeleteTargetSnapshot,
        coordinator: SessionCoordinator,
        iconStore: SubscriptionIconStore,
        bootstrapStore: BootstrapStore,
        snapshotStore: SnapshotStore,
        nowProvider: @escaping @Sendable () -> Date,
        onConfirmedAbsent: ((String) -> Void)?
    ) async -> DeleteVerifyOutcome {
        guard await coordinator.isCurrent(stamp: target.stamp),
              let client = await coordinator.currentClient() else {
            return .ignoredStale
        }
        do {
            _ = try await SubscriptionRepository(client: client).getByID(target.subscriptionID)
            guard await coordinator.isCurrent(stamp: target.stamp) else { return .ignoredStale }
            return .stillExists(message: "核对结果：『\(target.subscriptionName)』仍存在于服务端")
        } catch let apiError as APIError {
            guard await coordinator.isCurrent(stamp: target.stamp) else { return .ignoredStale }
            if apiError.statusCode == 404 {
                SubscriptionIcon().save(target.serverID, target.subscriptionID)
                iconStore.removeSubscription(serverID: target.serverID, subscriptionID: target.subscriptionID)
                onConfirmedAbsent?(target.subscriptionID)
                await bootstrapStore.invalidateAndRefresh(
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    nowProvider: nowProvider
                )
                return .confirmedAbsent(message: "核对结果：服务端已无『\(target.subscriptionName)』")
            }
            if apiError.statusCode == 401 || apiError.statusCode == 403 {
                return .unauthorized(message: "无权限核对删除状态，请重新登录")
            }
            if apiError.isNetworkOrTimeout {
                return .networkFailed(message: "仍无法连接服务器，请稍后刷新核对")
            }
            return .networkFailed(message: "核对失败：\(apiError.localizedDescription)")
        } catch {
            guard await coordinator.isCurrent(stamp: target.stamp) else { return .ignoredStale }
            return .networkFailed(message: "仍无法连接服务器，请稍后刷新核对")
        }
    }

    private static func isLikelyNetworkError(_ error: Error) -> Bool {
        if error is URLError { return true }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain
    }
}

private extension APIError {
    var isNetworkOrTimeout: Bool {
        if statusCode == nil { return true }
        if let code = statusCode, code == 0 || code == 408 || code == 504 { return true }
        return false
    }
}

struct SubscriptionDetail: View {
    @EnvironmentObject private var iconStore: SubscriptionIconStore
    @Environment(\.isAppLocked) private var isAppLocked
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
    @State private var pendingDelete: DeleteTargetSnapshot?
    @State private var pendingVerifyDelete: DeleteTargetSnapshot?
    @State private var isMutating = false
    @State private var pendingExpiredOnceActivate: Subscription?
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false
    @State private var canRetryReconcileOnly = false
    @State private var isRetryingReconcile = false

    private var rulesReady: Bool {
        store.rules != nil && !store.isLoadingRules && store.rulesErrorMessage == nil
    }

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
                        .disabled(!sub.isLifetime && !rulesReady)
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
                            let target = stamp.map {
                                DeleteTargetSnapshot.capture(
                                    subscription: sub,
                                    allSubscriptions: bootstrapStore.data?.subscriptions ?? [],
                                    stamp: $0,
                                    serverName: "当前实例",
                                    timezone: timezone
                                )
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                if !isAppLocked, let target {
                                    pendingDelete = target
                                }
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
                    cloneFrom: sub.withReminderRules(store.rules ?? []),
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
            if let sub = activeSub, let rules = store.rules {
                RuleEditor(
                    subscriptionID: subscriptionID,
                    initialRules: rules,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    allowAfterExpiry: !sub.isOnce,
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
                    },
                    onAcceptServerConflict: { _ in
                        if let stamp {
                            iconStore.resolveConflictAcceptServer(serverID: stamp.serverID, subscriptionID: sub.id)
                            showFeedback("已采用服务器图标版本", isError: false)
                            Task { await refreshAfterMutation() }
                        }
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
            "确定删除此订阅？",
            isPresented: Binding(
                get: { pendingDelete != nil && !isAppLocked },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { target in
            Button("确定删除", role: .destructive) {
                pendingDelete = nil
                deleteTarget(target)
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
                executeToggleStatus(target, next: true, deleteConfirmed: true)
            }
            .accessibilityIdentifier("detail_confirm_expired_once_activate_button")
            Button("取消", role: .cancel) {
                pendingExpiredOnceActivate = nil
            }
        } message: { _ in
            Text("该一次性订阅已过期，启用后可能立即移入回收站（7 天内可恢复），是否继续？")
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
        let mutationID = UUID().uuidString.lowercased()
        do {
            let saved = try await SubscriptionRepository(client: client).putIcon(
                subID: sub.id,
                expectedRevision: expectedRev,
                mutationID: mutationID,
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
                    localMutationID: mutationID,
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
                icon: preference,
                mutationID: mutationID
            )
            return .failed("图标暂未上传，已加入待同步队列：\(error.localizedDescription)")
        }
    }

    private func toggleStatus(_ sub: Subscription) {
        guard !isMutating else { return }
        let next = !sub.isActive
        if SubscriptionDraft.needsExpiredOnceReactivationConfirm(
            subscription: sub,
            nextActive: next,
            timezone: timezone,
            now: nowProvider()
        ) {
            pendingExpiredOnceActivate = sub
            return
        }
        executeToggleStatus(sub, next: next, deleteConfirmed: false)
    }

    private func executeToggleStatus(_ sub: Subscription, next: Bool, deleteConfirmed: Bool) {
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
                try await SubscriptionRepository(client: client).toggleStatus(
                    id: sub.id,
                    isActive: next,
                    deleteConfirmed: deleteConfirmed
                )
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

    private func deleteTarget(_ target: DeleteTargetSnapshot) {
        guard !isMutating else { return }
        isMutating = true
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
                onDeleted: { _ in
                    if let onDeleted {
                        onDeleted()
                    } else {
                        onReturnToList?()
                    }
                },
                onSyncDeviceReminders: onSyncDeviceReminders
            )
            isMutating = false
            switch outcome {
            case .deleted(let msg, let refreshFailed):
                showFeedback(msg, isError: refreshFailed)
            case .ambiguous(let msg):
                pendingVerifyDelete = target
                showFeedback(msg, isError: true)
            case .rejected(let msg):
                showFeedback(msg, isError: true)
            case .ignoredStaleOrInFlight:
                break
            }
        }
    }

    private func manageRules() {
        guard rulesReady else {
            showFeedback(store.rulesErrorMessage ?? "正在加载提醒规则，请稍后再试", isError: true)
            return
        }
        showingRuleEditor = true
    }

    private var renewalActions: some View {
        let renew = Button {
            showingRenewSheet = true
        } label: {
            Text("立即续订")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 32)
                .contentShape(Rectangle())
        }
        .nativeAction(prominent: true)
        .controlSize(.regular)
        .frame(maxWidth: 280, minHeight: 44)
        .accessibilityIdentifier("detail_renew_button")

        let shortcuts = HStack(spacing: 10) {
            Button(action: manageRules) {
                Label("管理提醒规则", systemImage: "bell")
            }
            .nativeAction()
            .accessibilityIdentifier("detail_quick_rules_button")

            Button { showingCloneSheet = true } label: {
                Label("复制为新订阅", systemImage: "doc.on.doc")
            }
            .nativeAction()
            .disabled(!rulesReady)
            .accessibilityIdentifier("detail_quick_clone_button")
        }
        .labelStyle(.iconOnly)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .fixedSize()

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                renew
                shortcuts
            }
            VStack(spacing: 8) {
                renew
                shortcuts
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .disabled(isMutating)
    }

    @ViewBuilder
    private func detailForm(_ sub: Subscription) -> some View {
        let daysLeft = sub.isLifetime ? nil : sub.parsedExpiryDate.map {
            CalendarDay.daysBetween(from: nowProvider(), to: $0, timezone: timezone)
        }
        let expiryDisplay = sub.isLifetime
            ? "永久有效"
            : (sub.parsedExpiryDate.map {
                CalendarDay.formatYYYYMMDD($0, timezone: timezone)
            } ?? (sub.expiryDate.isEmpty ? "日期待确认" : sub.expiryDate))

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
                                Text(sub.isLifetime ? "永久有效" : Appearance.statusLabel(isActive: sub.isActive, daysLeft: daysLeft))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(sub.isLifetime ? .green : Appearance.statusColor(isActive: sub.isActive, daysLeft: daysLeft))
                                Text(expiryDisplay)
                                    .font(.title3.weight(.semibold))
                                    .monospacedDigit()
                                if sub.useLunar && !sub.isLifetime {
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

                    if sub.canRenew {
                        renewalActions
                    }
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
                detailRow(label: "订阅模式", value: sub.mode.label)
                if sub.isRecurring {
                    detailRow(label: "自动续订", value: sub.autoRenew ? "已开启" : "已关闭")
                }
                if sub.isOnce, let act = ExpiryAction.tryParse(sub.expiryAction) {
                    detailRow(label: "过期处理", value: act.label)
                }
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

            if !sub.isLifetime {
                RuleActionsSection(
                subscriptionID: subscriptionID,
                rules: store.rules ?? sub.reminderRules,
                isLoading: store.isLoadingRules && store.rules == nil,
                errorMessage: store.rulesErrorMessage,
                stamp: stamp,
                coordinator: coordinator,
                onManageRules: manageRules,
                onRetryLoad: reload,
                onRulesMutated: { message in
                    await refreshAfterMutationAndReconcile(message: message)
                },
                onFeedback: { text, isErr in
                    showFeedback(text, isError: isErr)
                }
            )
            }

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
