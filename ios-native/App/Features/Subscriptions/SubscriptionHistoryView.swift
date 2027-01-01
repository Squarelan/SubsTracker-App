import SwiftUI
import SubsTrackerCore

struct SubscriptionHistoryView: View {
    @StateObject private var store = SubscriptionHistoryStore()
    @State private var selectedState: String
    @State private var searchQuery: String = ""
    @State private var pendingRestore: SubscriptionHistoryItem?
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false

    let coordinator: SessionCoordinator
    let bootstrapStore: BootstrapStore
    let snapshotStore: SnapshotStore
    let stamp: SessionStamp?
    let nowProvider: @Sendable () -> Date
    var onRestored: (() async -> Void)? = nil

    init(
        initialState: String = "archived",
        coordinator: SessionCoordinator,
        bootstrapStore: BootstrapStore,
        snapshotStore: SnapshotStore,
        stamp: SessionStamp?,
        nowProvider: @escaping @Sendable () -> Date,
        onRestored: (() async -> Void)? = nil
    ) {
        self._selectedState = State(initialValue: initialState == "trashed" ? "trashed" : "archived")
        self.coordinator = coordinator
        self.bootstrapStore = bootstrapStore
        self.snapshotStore = snapshotStore
        self.stamp = stamp
        self.nowProvider = nowProvider
        self.onRestored = onRestored
    }

    private var timezone: String {
        bootstrapStore.data?.timezone ?? "Asia/Shanghai"
    }

    var body: some View {
        List {
            if let feedbackMessage {
                Section {
                    StatusBanner(
                        icon: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                        text: feedbackMessage,
                        tint: feedbackIsError ? .red : .green
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            Section {
                Picker("状态", selection: $selectedState) {
                    Text("已归档").tag("archived")
                    Text("回收站").tag("trashed")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("history_state_picker")
            }

            if store.isLoading && store.items.isEmpty {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("正在加载…").foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
            } else if let err = store.errorMessage {
                Section {
                    EmptyStateView(
                        systemImage: "wifi.exclamationmark",
                        title: "加载失败",
                        description: err,
                        actionTitle: "重试",
                        action: reload
                    )
                }
            } else if store.items.isEmpty {
                Section {
                    EmptyStateView(
                        systemImage: selectedState == "trashed" ? "trash" : "archivebox",
                        title: selectedState == "trashed" ? "回收站为空" : "暂无已归档订阅",
                        description: searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "一次性订阅过期后按所选策略进入此处"
                            : "未找到匹配「\(searchQuery)」的记录"
                    )
                }
            } else {
                Section {
                    ForEach(store.items) { item in
                        historyRow(item)
                    }
                }
                if let cursor = store.nextCursor, !cursor.isEmpty {
                    Section {
                        Button {
                            store.loadMore(stamp: stamp, coordinator: coordinator)
                        } label: {
                            HStack {
                                Spacer()
                                if store.isLoadingMore {
                                    ProgressView()
                                        .padding(.trailing, 6)
                                    Text("加载中…")
                                } else {
                                    Text("加载更多")
                                }
                                Spacer()
                            }
                        }
                        .disabled(store.isLoadingMore)
                        .accessibilityIdentifier("history_load_more_button")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(selectedState == "trashed" ? "回收站" : "已归档")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: "搜索归档或回收站订阅")
        .onSubmit(of: .search) { reload() }
        .refreshable { reload() }
        .task(id: "\(selectedState)-\(stamp?.serverID ?? "")-\(searchQuery)") {
            if !searchQuery.isEmpty {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { return }
            }
            reload()
        }
        .alert(
            "恢复订阅",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            presenting: pendingRestore
        ) { item in
            Button("确认恢复") {
                pendingRestore = nil
                performRestore(item)
            }
            .accessibilityIdentifier("history_confirm_restore_button")
            Button("取消", role: .cancel) {
                pendingRestore = nil
            }
        } message: { _ in
            Text("恢复后将保留已过期记录，不会再次自动删除")
        }
    }

    private func historyRow(_ item: SubscriptionHistoryItem) -> some View {
        let busy = store.restoringIDs.contains(item.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name.isEmpty ? "未命名订阅" : item.name)
                    .font(.body.weight(.semibold))
                Text(metaLine(item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Button(busy ? "恢复中…" : "恢复") {
                pendingRestore = item
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!item.canRestore || busy)
            .accessibilityIdentifier("history_restore_\(item.id)")
        }
        .padding(.vertical, 2)
    }

    private func metaLine(_ item: SubscriptionHistoryItem) -> String {
        var parts: [String] = []
        if let expDay = item.expiryDay, !expDay.isEmpty {
            parts.append("到期 \(expDay)")
        } else if let expDate = item.expiryDate, !expDate.isEmpty {
            parts.append("到期 \(CalendarDay.displayDate(expDate, timezone: timezone))")
        }
        if let amt = item.amount {
            parts.append(CurrencyFormat.format(amt, currency: item.currency))
        }
        if selectedState == "trashed", let purgeAt = item.purgeAt, let purgeDate = DateParsing.parseISO8601(purgeAt) {
            let leftHours = Int(ceil(purgeDate.timeIntervalSince(nowProvider()) / 3600.0))
            parts.append(leftHours > 0 ? "约 \(leftHours) 小时后清理" : "已过恢复期")
        }
        return parts.joined(separator: " · ")
    }

    private func reload() {
        store.load(state: selectedState, query: searchQuery, stamp: stamp, coordinator: coordinator)
    }

    private func performRestore(_ item: SubscriptionHistoryItem) {
        Task {
            let result = await store.restore(item: item, stamp: stamp, coordinator: coordinator)
            switch result {
            case .success:
                feedbackMessage = "已恢复并改为保留记录"
                feedbackIsError = false
                await bootstrapStore.invalidateAndRefresh(
                    coordinator: coordinator,
                    snapshotStore: snapshotStore,
                    nowProvider: nowProvider
                )
                if let onRestored {
                    await onRestored()
                }
            case .failure(let error):
                if let apiErr = error as? APIError, apiErr.statusCode == 410 {
                    feedbackMessage = "已超过 7 天恢复期限，记录已清理"
                    reload()
                } else if let apiErr = error as? APIError, apiErr.statusCode == 409 {
                    feedbackMessage = "记录状态已变更，列表已刷新：\(apiErr.localizedDescription)"
                    reload()
                } else {
                    feedbackMessage = "恢复失败：\(error.localizedDescription)"
                }
                feedbackIsError = true
            }
        }
    }
}
